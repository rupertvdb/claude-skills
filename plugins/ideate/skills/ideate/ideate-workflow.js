export const meta = {
  name: 'ideate',
  description: 'Ideas through distinct lenses, judged against a rubric, then the survivors refined and red-teamed',
  whenToUse: 'Run by the /ideate skill after its fit check and the user go-ahead. Needs args: {problem, contextPack, rubric, lenses}.',
  phases: [
    { title: 'Generate', detail: 'one committed idea per lens' },
    { title: 'Judge', detail: 'score against the rubric, keep the best', model: 'opus' },
    { title: 'Refine', detail: 'strengthen each survivor' },
    { title: 'Red-team', detail: 'a fresh reviewer tries to break each survivor', model: 'opus' },
    { title: 'Decide', detail: 'recommendation, runner-up, open risks', model: 'opus' },
  ],
}

// ---------------------------------------------------------------------------
// Inputs. The /ideate skill builds these; see SKILL.md "Step 4".
//   problem        string   the question, stated so a stranger could answer it
//   contextPack    string   the facts every agent needs (excerpts, constraints, file paths)
//   rubric         [{criterion, weight, meaning}]   what "best" means, 2 to 6 rows
//   lenses         [{key, brief}]                    3 to 8 distinct angles
//   quick          boolean  one round: generate + judge only
//   generatorModel string   default 'sonnet' ('haiku' only for context-free problems)
//   refineModel    string   default 'sonnet'
//   judgeModel     string   default 'opus' (judge, red-team and decide)
//   maxSurvivors   number   default 3 (2 when more than 6 lenses), never above 3
//   thirdRound     'auto' | 'never' | 'always'   default 'auto'
//
// Bad input throws before any agent runs. Once agents have run the script never
// throws: it returns what it has, with status 'partial' and the reason in failures.
// ---------------------------------------------------------------------------
const input = typeof args === 'string' ? JSON.parse(args) : args
if (!input || typeof input !== 'object') {
  throw new Error('ideate: pass args as an object {problem, contextPack, rubric, lenses}')
}
const problem = String(input.problem || '').trim()
const contextPack = String(input.contextPack || '').trim()
const rubric = Array.isArray(input.rubric) ? input.rubric : []
const lenses = Array.isArray(input.lenses) ? input.lenses : []
const quick = input.quick === true
const generatorModel = input.generatorModel || 'sonnet'
const refineModel = input.refineModel || 'sonnet'
const judgeModel = input.judgeModel || 'opus'
const thirdRound = ['auto', 'never', 'always'].includes(input.thirdRound) ? input.thirdRound : 'auto'
const survivorDefault = lenses.length > 6 ? 2 : 3
const maxSurvivors = quick ? 2 : Math.max(1, Math.min(survivorDefault, Number(input.maxSurvivors) || survivorDefault))

if (!problem) throw new Error('ideate: args.problem is empty')
if (rubric.length < 2 || rubric.length > 6) throw new Error('ideate: args.rubric needs 2 to 6 rows')
if (lenses.length < 3 || lenses.length > 8) throw new Error('ideate: args.lenses needs 3 to 8 lenses')
if (rubric.some(r => !r || !r.criterion)) throw new Error('ideate: every rubric row needs a criterion')
if (lenses.some(l => !l || !l.key || !l.brief)) throw new Error('ideate: every lens needs a key and a brief')
if (lenses.some(l => typeof l.key !== 'string' || typeof l.brief !== 'string')) throw new Error('ideate: lens key and brief must be strings')
if (new Set(lenses.map(l => l.key)).size !== lenses.length) throw new Error('ideate: lens keys must be unique')
if (rubric.some(r => typeof r.criterion !== 'string')) throw new Error('ideate: every rubric criterion must be a string')
if (new Set(rubric.map(r => r.criterion.toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim())).size !== rubric.length) {
  throw new Error('ideate: rubric criteria must be unique')
}

// ---------------------------------------------------------------------------
// Shared pieces
// ---------------------------------------------------------------------------
const READ_ONLY =
  'This is a thinking job and it is read-only. Do not create, edit or delete any file, and do not run ' +
  'any command that changes anything. You may open files the context pack names to check a detail. ' +
  'Do not search or fetch anything from the web: work from the context pack, those files and what you ' +
  'already know. Your final output is data for another program, not a message to a person.'

const rubricText = rubric
  .map((r, i) => `${i + 1}. ${r.criterion} (weight ${Number(r.weight) || 1}): ${r.meaning || ''}`)
  .join('\n')

const brief =
  `## The problem\n${problem}\n\n` +
  `## What is already known (the context pack)\n${contextPack || '(nothing supplied: this problem needs no local facts)'}`

const norm = s => String(s || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim()
const maxTotal = rubric.reduce((t, r) => t + 5 * (Number(r.weight) || 1), 0)
const failures = []
const lensKeys = lenses.map(l => l.key)
const models = { generator: generatorModel, refine: refineModel, judge: judgeModel }

// Every agent goes through here, so the count is right even when one fails, and a
// failure becomes null instead of ending the run. Only a THROWN error is retried
// (bad structured output, for example). A null means the user skipped the agent or
// it died for good: that is respected, never re-spawned.
let agentsRun = 0
const run = async (prompt, opts, tries) => {
  for (let attempt = 1; attempt <= (tries || 1); attempt++) {
    agentsRun++
    try {
      const out = await agent(prompt, attempt === 1 ? opts : { ...opts, label: `${opts.label} (retry)`.slice(0, 70) })
      if (out) return out
      log(`${opts.label}: returned nothing (skipped or died), not retried`)
      return null
    } catch (e) {
      log(`${opts.label}: failed (attempt ${attempt}): ${String((e && e.message) || e).slice(0, 160)}`)
    }
  }
  return null
}

// ---------------------------------------------------------------------------
// Schemas
// ---------------------------------------------------------------------------
const strings = { type: 'array', items: { type: 'string' } }

const IDEA_SCHEMA = {
  type: 'object',
  properties: {
    title: { type: 'string' },
    summary: { type: 'string', description: 'Two or three plain sentences: what this approach is.' },
    how_it_works: { type: 'string', description: 'The mechanism, concrete enough to argue with.' },
    first_steps: strings,
    strengths: strings,
    risks: strings,
    assumptions: {
      type: 'array',
      items: { type: 'string' },
      description: 'Everything this idea depends on that the context pack does not establish.',
    },
  },
  required: ['title', 'summary', 'how_it_works', 'first_steps', 'strengths', 'risks', 'assumptions'],
}

// Lens keys are an enum so a score or a survivor always points at an idea that exists.
const judgeSchema = lensKeys => ({
  type: 'object',
  properties: {
    scores: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          lens: { type: 'string', enum: lensKeys },
          title: { type: 'string' },
          criteria: {
            type: 'array',
            items: {
              type: 'object',
              properties: {
                criterion: { type: 'string', enum: rubric.map(r => String(r.criterion)) },
                score: { type: 'integer', minimum: 1, maximum: 5 },
                reason: { type: 'string' },
              },
              required: ['criterion', 'score', 'reason'],
            },
          },
          note: { type: 'string' },
        },
        required: ['lens', 'title', 'criteria'],
      },
    },
    survivors: {
      type: 'array',
      minItems: 1,
      items: {
        type: 'object',
        properties: {
          name: { type: 'string', description: 'A short name, under ten words.' },
          built_from: { type: 'array', minItems: 1, items: { type: 'string', enum: lensKeys }, description: 'Lens keys this survivor draws on.' },
          approach: { type: 'string', description: 'The full approach to carry forward, merged if it is a merge.' },
          why_kept: { type: 'string' },
          weaknesses: strings,
          grafts: { type: 'array', items: { type: 'string' }, description: 'Parts of dropped ideas worth adding.' },
        },
        required: ['name', 'built_from', 'approach', 'why_kept', 'weaknesses', 'grafts'],
      },
    },
    dropped: {
      type: 'array',
      items: {
        type: 'object',
        properties: { lens: { type: 'string', enum: lensKeys }, reason: { type: 'string' } },
        required: ['lens', 'reason'],
      },
    },
    missing: { type: 'array', items: { type: 'string' }, description: 'Angles nobody covered.' },
  },
  required: ['scores', 'survivors', 'dropped', 'missing'],
})

const REFINED_SCHEMA = {
  type: 'object',
  properties: {
    title: { type: 'string' },
    summary: { type: 'string' },
    plan: { type: 'string', description: 'How it works now, start to finish.' },
    steps: strings,
    changes_made: { type: 'array', items: { type: 'string' }, description: 'What changed from the version you were given, and why.' },
    unresolved: { type: 'array', items: { type: 'string' }, description: 'Weaknesses you could not fix, stated plainly.' },
    assumptions: { type: 'array', items: { type: 'string' }, description: 'Everything the plan depends on that the context pack does not establish, including assumptions inherited from the source ideas.' },
  },
  required: ['title', 'summary', 'plan', 'steps', 'changes_made', 'unresolved', 'assumptions'],
}

const REDTEAM_SCHEMA = {
  type: 'object',
  properties: {
    findings: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          severity: { type: 'string', enum: ['fatal', 'major', 'minor'] },
          issue: { type: 'string' },
          evidence: { type: 'string' },
          fix: { type: 'string' },
        },
        required: ['severity', 'issue', 'evidence', 'fix'],
      },
    },
    verdict: { type: 'string', enum: ['sound', 'fixable', 'broken'] },
    summary: { type: 'string' },
  },
  required: ['findings', 'verdict', 'summary'],
}

// The decision points at candidates by id (A, B, C), never by a name it could reword.
const decisionSchema = ids => ({
  type: 'object',
  properties: {
    recommendation: {
      type: 'object',
      properties: {
        candidate_id: { type: 'string', enum: ids },
        plan: { type: 'string', description: 'The plan as it should stand once the review findings are taken into account.' },
        steps: strings,
        why: { type: 'string' },
        survives_review: { type: 'boolean', description: 'False when no candidate is a good answer and this is only the least bad.' },
      },
      required: ['candidate_id', 'plan', 'steps', 'why', 'survives_review'],
    },
    runner_up: {
      type: 'object',
      properties: {
        candidate_id: { type: 'string', enum: [...ids, 'none'] },
        why_it_lost: { type: 'string' },
      },
      required: ['candidate_id', 'why_it_lost'],
    },
    open_risks: strings,
    questions_for_user: { type: 'array', items: { type: 'string' }, description: 'Things only the person who owns the problem can answer.' },
    another_round: {
      type: 'object',
      properties: { needed: { type: 'boolean' }, reason: { type: 'string' } },
      required: ['needed', 'reason'],
    },
    confidence: { type: 'string', enum: ['low', 'medium', 'high'] },
    confidence_reason: { type: 'string' },
  },
  required: ['recommendation', 'runner_up', 'open_risks', 'questions_for_user', 'another_round', 'confidence', 'confidence_reason'],
})

// ---------------------------------------------------------------------------
// Prompts
// ---------------------------------------------------------------------------
const generatePrompt = lens =>
  `You are one of ${lenses.length} people independently proposing how to solve the problem below. ` +
  `Each of the others works from a different angle, and you will not see their work.\n\n` +
  `Your angle is "${lens.key}": ${lens.brief}\n\n` +
  `Propose ONE approach that commits fully to that angle. A sharp, one-sided idea is more useful here ` +
  `than a balanced one, because a judge compares and combines the ideas afterwards. Ground it in the ` +
  `context pack. List as an assumption anything your idea depends on that the pack does not establish, ` +
  `so nobody mistakes a guess for a fact.\n\n` +
  `The judge will score against the criteria below. They tell you what matters; do not water the idea ` +
  `down to cover every one of them.\n${rubricText}\n\n${brief}\n\n${READ_ONLY}`

const judgePrompt = ideas =>
  `Several people each proposed an approach to the problem below, each from a different angle and ` +
  `without seeing the others. Judge them.\n\n` +
  `1. Score every idea from 1 to 5 on every criterion, with a one-line reason each.\n` +
  `2. Keep at least one and at most ${maxSurvivors}${quick ? ' as the shortlist' : ' to carry forward'}, listed best first. ` +
  `A survivor may be one idea as proposed or a merge of two. Keep survivors that differ from each other ` +
  `in kind, not two versions of the same thing. For each, give a short name, the lens keys it is built ` +
  `from, the full approach, ${quick ? 'its main weaknesses' : 'the weaknesses the next round must fix'}, ` +
  `and any part of a dropped idea worth grafting in.\n` +
  `3. Give every dropped idea a one-line reason.\n` +
  `4. Name any angle that nobody covered and that could beat what is here.\n\n` +
  `Score substance, not polish: a rough idea that fits the facts beats a fluent one that ignores them. ` +
  `Mark down any idea that rests on an assumption the context pack contradicts or leaves open.\n\n` +
  `## Criteria\n${rubricText}\n\n${brief}\n\n` +
  `## The ideas\n${ideas
    .map(i => `### Lens "${i.lens}": ${i.idea.title}\n${JSON.stringify(i.idea, null, 2)}`)
    .join('\n\n')}\n\n${READ_ONLY}`

const refinePrompt = (item, round) =>
  `Round ${round} of a design exercise. Below is an approach that survived judging, with the problems ` +
  `found in it${item.grafts.length ? ' and parts of other ideas worth adding' : ''}. Produce the stronger version.\n\n` +
  `Fix each problem, or say plainly in "unresolved" why it cannot be fixed. ` +
  `${item.grafts.length ? 'Add a graft only where it truly improves the approach. ' : ''}` +
  `Keep what made the approach good: this is a repair, not a rewrite into something safer and vaguer. ` +
  `Make the plan concrete enough that someone could start work from it. Carry forward every assumption ` +
  `the plan still depends on${item.sources.length ? ', including the ones its source ideas listed' : ''}.\n\n` +
  `## Criteria it will be judged on\n${rubricText}\n\n${brief}\n\n` +
  `## The approach: ${item.name}\n${item.approach}\n\n` +
  `## Problems to fix\n${item.weaknesses.length ? item.weaknesses.map(w => `- ${w}`).join('\n') : '- (none listed: tighten and make concrete)'}\n\n` +
  `${item.grafts.length ? `## Worth grafting in\n${item.grafts.map(g => `- ${g}`).join('\n')}\n\n` : ''}` +
  `${item.sources.length ? `## The original ideas it was built from\n${item.sources.map(s => `### Lens "${s.lens}"\n${JSON.stringify(s.idea, null, 2)}`).join('\n\n')}\n\n` : ''}` +
  `${READ_ONLY}`

const redTeamPrompt = refined =>
  `Your only job is to find what is wrong with the proposal below. You have not seen how it was ` +
  `produced and you have no stake in it. Check its claims against the context pack and the files it names.\n\n` +
  `Hunt for: a fatal flaw; an assumption that is false or unproven; a step that is much harder than it ` +
  `claims; a failure path nobody planned for; a way it makes something that works today worse; a much ` +
  `cheaper way to reach the same end.\n\n` +
  `Grade each finding. "fatal" means the approach cannot work as proposed. "major" means it needs a real ` +
  `change. "minor" means a detail. Give the evidence for each and what would fix it. If you find nothing ` +
  `serious, say so and return few findings: padding the list hides the ones that matter.\n\n${brief}\n\n` +
  `## The proposal: ${refined.title}\n${JSON.stringify(refined, null, 2)}\n\n${READ_ONLY}`

const decidePrompt = (candidates, scoreTable, history) =>
  `Choose between the candidate approaches below. Each was ${candidates.some(c => c.unrefined) ? 'refined (unless marked otherwise)' : 'refined'} ` +
  `and then attacked by an independent reviewer; the reviewer's findings are attached.\n\n` +
  `Return: the candidate you recommend, by its id, with its plan as it should stand after the findings ` +
  `are taken into account; the runner-up, by its id, and the specific reason it lost; the risks that ` +
  `remain open; and any question only the person who owns the problem can answer.\n\n` +
  `The runner-up must be one of the candidates listed here. ` +
  `${candidates.length < 2 ? 'There is only one candidate, so the runner-up is "none". ' : ''}` +
  `Ideas dropped in round 1 were never reviewed and cannot be the runner-up.\n\n` +
  `Set another_round.needed to true only when the reviewer raised a fatal or major finding against your ` +
  `recommendation that is a new kind of problem (not a detail) and that one more round of repair could ` +
  `plausibly fix. If no candidate survives its review, set survives_review to false and say so; do not ` +
  `present the least bad one as a good answer.\n\n` +
  `## Criteria\n${rubricText}\n\n${brief}\n\n` +
  `## Round 1 scores of the original ideas (weighted, out of ${maxTotal})\n${scoreTable.map(s => `- ${s.lens}: ${s.title} = ${s.total}`).join('\n')}\n\n` +
  `${history ? `## Earlier round\n${history}\n\n` : ''}` +
  `## Candidates\n${candidates
    .map(
      c =>
        `### Candidate ${c.id}: ${c.name} (built from: ${c.built_from.join(', ')})${c.unrefined ? ' [NOT refined: the refine step failed, this is the judge\'s version]' : ''}\n` +
        `**Proposal**\n${JSON.stringify(c.refined, null, 2)}\n**Independent review**\n${JSON.stringify(c.redteam, null, 2)}`
    )
    .join('\n\n')}\n\n${READ_ONLY}`

// ---------------------------------------------------------------------------
// Round 1: generate, then judge (a barrier: the judge needs every idea at once)
// ---------------------------------------------------------------------------
phase('Generate')
const generated = await parallel(
  lenses.map(lens => () =>
    run(generatePrompt(lens), {
      label: `idea:${lens.key}`,
      phase: 'Generate',
      schema: IDEA_SCHEMA,
      model: generatorModel,
    }, 2).then(idea => (idea ? { lens: lens.key, idea } : null))
  )
)
const ideas = generated.filter(Boolean)
lenses.forEach((lens, i) => {
  if (!generated[i]) failures.push(`generator "${lens.key}" returned nothing`)
})
log(`${ideas.length} of ${lenses.length} ideas in`)
if (ideas.length < 2) {
  failures.push(`only ${ideas.length} of ${lenses.length} generators returned an idea: too few to judge`)
  return { status: 'partial', stoppedAt: 'generate', mode: quick ? 'quick' : 'full', models, agentsRun, round1: { lenses: lensKeys, ideas }, failures }
}

phase('Judge')
const judge = await run(judgePrompt(ideas), { label: 'judge', phase: 'Judge', schema: judgeSchema(ideas.map(i => i.lens)), model: judgeModel }, 2)
if (!judge) {
  failures.push('the judge failed: the ideas are returned unscored')
  return { status: 'partial', stoppedAt: 'judge', mode: quick ? 'quick' : 'full', models, agentsRun, round1: { lenses: lensKeys, ideas }, failures }
}

const scoreTable = judge.scores
  .map(s => {
    const seen = new Set()
    let total = 0
    s.criteria.forEach(c => {
      const row = rubric.find(r => norm(r.criterion) === norm(c.criterion))
      if (!row || seen.has(norm(c.criterion))) return
      seen.add(norm(c.criterion))
      total += c.score * (Number(row.weight) || 1)
    })
    if (seen.size !== rubric.length) {
      failures.push(`scores for "${s.lens}" cover ${seen.size} of ${rubric.length} criteria: its total is not comparable`)
    }
    return { lens: s.lens, title: s.title, total, complete: seen.size === rubric.length, criteria: s.criteria, note: s.note || '' }
  })
  .sort((a, b) => b.total - a.total)
ideas.forEach(i => {
  if (!scoreTable.some(s => s.lens === i.lens)) failures.push(`the judge gave no score for "${i.lens}"`)
})

let kept = judge.survivors
if (!kept.length) {
  // The schema asks for at least one; this is the backstop if the judge still keeps none.
  const top = (scoreTable[0] && ideas.find(i => i.lens === scoreTable[0].lens)) || ideas[0]
  kept = [{ name: top.idea.title, built_from: [top.lens], approach: JSON.stringify(top.idea, null, 2), why_kept: 'The judge kept none; the top-scored idea is carried forward.', weaknesses: [], grafts: [] }]
  failures.push('the judge kept no survivors: the top-scored idea was carried forward instead')
}
if (kept.length > maxSurvivors) {
  const cut = kept.slice(maxSurvivors).map(s => s.name)
  log(`judge kept ${kept.length}; carrying ${maxSurvivors}, dropping: ${cut.join(', ')}`)
  failures.push(`survivors over the cap were dropped: ${cut.join(', ')}`)
}
const IDS = ['A', 'B', 'C']
const survivors = kept.slice(0, maxSurvivors).map((s, i) => ({
  id: IDS[i],
  ...s,
  sourceScores: s.built_from.map(k => {
    const row = scoreTable.find(x => x.lens === k)
    return { lens: k, total: row ? row.total : null }
  }),
}))
log(`survivors: ${survivors.map(s => `${s.id} = ${s.name}`).join(' | ')}`)

const round1 = { lenses: lensKeys, ideas, scoreTable, maxTotal, survivors, dropped: judge.dropped, missing: judge.missing }

if (quick) {
  return { status: 'complete', mode: 'quick', models, agentsRun, round1, failures }
}

// ---------------------------------------------------------------------------
// Round 2: each survivor is refined, then attacked by a reviewer with fresh context.
// A pipeline, so one survivor's review can start while another is still being refined.
// A step that errors is tried once more. A survivor whose refine still fails goes to review
// in the judge's version (marked unrefined); one whose review fails is dropped and listed.
// ---------------------------------------------------------------------------
const refineAndAttack = (items, round, allowUnrefined) =>
  pipeline(
    items,
    async item => {
      const refined = await run(
        refinePrompt(item, round),
        { label: `refine r${round}:${item.id} ${item.name}`.slice(0, 60), phase: 'Refine', schema: REFINED_SCHEMA, model: refineModel },
        2
      )
      if (refined) return { refined, unrefined: false }
      if (!allowUnrefined) throw new Error('refine failed')
      failures.push(`candidate ${item.id} "${item.name}": refine failed, reviewed in the judge's version`)
      return {
        unrefined: true,
        refined: { title: item.name, summary: item.why_kept || '', plan: item.approach, steps: [], changes_made: [], unresolved: item.weaknesses, assumptions: item.sources.flatMap(s => s.idea.assumptions || []) },
      }
    },
    async (prev, item) => {
      const redteam = await run(
        redTeamPrompt(prev.refined),
        { label: `red-team r${round}:${item.id} ${item.name}`.slice(0, 60), phase: 'Red-team', schema: REDTEAM_SCHEMA, model: judgeModel },
        2
      )
      if (!redteam) throw new Error('red-team failed')
      return { id: item.id, name: item.name, built_from: item.built_from, sourceScores: item.sourceScores || [], refined: prev.refined, unrefined: prev.unrefined, redteam }
    }
  )

const sourcesFor = keys => ideas.filter(i => keys.includes(i.lens))
const round2Raw = await refineAndAttack(survivors.map(s => ({ ...s, sources: sourcesFor(s.built_from) })), 2, true)
let candidates = round2Raw.filter(Boolean)
survivors.forEach((s, i) => {
  if (!round2Raw[i]) failures.push(`candidate ${s.id} "${s.name}" was lost in round 2: its review failed`)
})
if (!candidates.length) {
  failures.push('no survivor made it through round 2: there is no decision')
  return { status: 'partial', stoppedAt: 'round 2', mode: 'full', models, agentsRun, round1, round2: { candidates }, round3: null, decision: null, failures }
}

phase('Decide')
const decide = (cands, history, label) =>
  run(decidePrompt(cands, scoreTable, history), { label, phase: 'Decide', schema: decisionSchema(cands.map(c => c.id)), model: judgeModel }, 2)

let decision = await decide(candidates, '', 'decide')
if (!decision) {
  failures.push('the decision agent failed: the candidates and their reviews are returned without a decision')
  return { status: 'partial', stoppedAt: 'decide', mode: 'full', models, agentsRun, round1, round2: { candidates }, round3: null, decision: null, failures }
}

// ---------------------------------------------------------------------------
// Round 3 (only when the decision says a new kind of problem is still open, or
// thirdRound is 'always'): repair the recommended candidate against its review,
// attack it again, decide again. The candidate is found by id.
// ---------------------------------------------------------------------------
let round3 = null
const wantsThird = thirdRound === 'always' || (thirdRound === 'auto' && decision.another_round.needed)
const winner = candidates.find(c => c.id === decision.recommendation.candidate_id)
if (wantsThird && !winner) {
  failures.push(`round 3 skipped: the decision named candidate "${decision.recommendation.candidate_id}", which is not in the list`)
} else if (wantsThird) {
  const reason = decision.another_round.needed ? decision.another_round.reason : 'forced (thirdRound = always)'
  const serious = winner.redteam.findings.filter(f => f.severity !== 'minor')
  const toFix = (serious.length ? serious : winner.redteam.findings).map(
    f => `[${f.severity}] ${f.issue} (evidence: ${f.evidence}; suggested fix: ${f.fix})`
  )
  log(`round 3 on candidate ${winner.id} "${winner.name}": ${reason}`)
  const [again] = await refineAndAttack(
    [{ id: winner.id, name: winner.name, built_from: winner.built_from, sourceScores: winner.sourceScores, approach: JSON.stringify(winner.refined, null, 2), weaknesses: toFix, grafts: [], sources: [] }],
    3,
    false
  )
  if (!again) {
    failures.push('round 3 was wanted but its refine or review failed: the round 2 decision stands')
  } else {
    const candidates3 = candidates.map(c => (c.id === winner.id ? again : c))
    const history =
      `Round 2 recommended candidate ${winner.id} and a further round ran because: ${reason}. ` +
      `Candidate ${winner.id} below is that approach after repair and a fresh review. The other candidates are unchanged.`
    const decision3 = await decide(candidates3, history, 'decide:round-3')
    if (decision3) {
      round3 = { reason, repaired: again, round2Decision: decision }
      candidates = candidates3
      decision = decision3
    } else {
      failures.push('round 3 ran but its decision agent failed: the round 2 decision stands')
      round3 = { reason, repaired: again, round2Decision: null }
    }
  }
}

return {
  status: 'complete',
  mode: 'full',
  models,
  agentsRun,
  round1,
  round2: { candidates: round2Raw.filter(Boolean) },
  round3,
  finalCandidates: candidates,
  decision,
  failures,
}
