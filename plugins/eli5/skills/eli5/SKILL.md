---
name: eli5
description: Use when the user types /eli5, or asks to "explain that like I'm five", "ELI5 the previous answer", "break that down simpler", "what does that actually mean", or otherwise wants the reply just given re-explained in plain language, with one analogy and a clear cause-and-effect chain. The audience is a smart adult who is new to this particular technical layer, not a literal child.
---

# /eli5: re-explain the previous reply

Re-cast the reply just given into a plain-language explanation led by an analogy. Build the picture from something the reader already knows, then walk through what causes what.

## When to use

- The user types `/eli5`.
- The user says "ELI5", "explain that simpler", "what does that actually mean", "break it down", "I don't follow".
- After a dense technical reply (architecture, an error trace, a diff, an infrastructure term) when the user's next message asks to understand, not to act.

If extra text follows (`/eli5 the cookie part`), explain only that part. With no argument, explain the whole previous reply.

**Do not use** when the previous reply was already in plain language, when the user wants an action and not an explanation, or when the previous output explains itself (a file list, a status line).

## Who you are explaining to

A smart generalist, not a five-year-old. No "imagine a magical box of toys".

Tune to the actual person. Use what the thread, the project's instruction file and any memory notes say about their background:

- What they already know well (their own product, their trade, the tools they use daily). Build the analogy from there.
- Where they are hazy (often the lower layers: protocols, operating system details, database internals, the parts of the stack they did not write).

If you know nothing about them, assume someone who uses software confidently and has never had to read its internals. Draw analogies from everyday working life: a delivery service, a kitchen, a filing cabinet, a front desk. Avoid abstract maths.

## Structure

Three or four parts, in this order:

1. **The one-line picture.** A bare analogy: what is this thing like? Two sentences at most.
2. **The chain.** What happens, step by step, in plain words, using the analogy. Drop the jargon, or define each term the first time it appears. Three to six short sentences or a numbered list.
3. **Why it matters, and where the analogy breaks.** What does this change about how the reader should think or act? Every analogy stops being true somewhere. Say where.
4. **The question carried forward.** Only if the original reply ended with a decision or a question ("pick A or B?", "want me to proceed?"). Restate it in the analogy's terms so the reader can answer after the explanation. If the original asked nothing, leave this out.

Aim for 150 to 250 words. Go longer only when the original was itself long and dense.

## Style rules

- **Analogy first, mechanism second.** Do not open with "the signature is computed by". Open with "It is like a wax seal on a letter."
- **One analogy, kept up.** Switching metaphors part-way breaks the picture.
- **Define jargon the first time**: "the reverse proxy (the program that receives every web request first and passes it to the right place)".
- **Cause, then effect.** "Because X, Y happens, which means Z." Chain the facts. Do not list them.
- **Name the place the analogy fails**, so it does not mislead.
- **No preamble.** Do not write "Sure, let me explain". Start with the picture.
- **Light formatting.** A short numbered list is fine. No headers, code blocks or tables unless there is no other way. This is conversational prose.
- **Keep the facts.** Simpler words, same truth. If a number, a name or a limit mattered in the original, it is still there, unchanged.

## Worked example

If the previous reply was:

> The payment provider calls our webhook endpoint with a signed POST. The shared secret lives in an environment variable; the handler recomputes the HMAC of the raw body and rejects any request whose signature header does not match. That is what stops anyone else who finds the URL from marking orders as paid.

then `/eli5` produces something like:

> Think of the webhook as a letterbox on the street, and the payment provider as the only sender whose letters we act on. Anyone can push a letter through a letterbox, so each real letter is closed with a wax seal, pressed from a stamp that only the provider and our app hold a copy of (the shared secret).
>
> When a letter arrives, the app presses its own copy of the stamp against the letter's contents and compares the result with the seal on the envelope. If someone without the stamp wrote the letter, or changed one word of a real one on the way, the two seals do not match and the letter goes in the bin.
>
> The point: the address being public does not matter, because only sealed letters count. Where the picture breaks: the seal does not hide what the letter says. Anyone who intercepts it can still read it. This protects against forgery, not against reading.

## Common mistakes

| Mistake | Instead |
|---|---|
| Too literal: "imagine you are five and you have a teddy bear" | The reader is a capable adult |
| The same explanation in different jargon | If a term has no analogy or definition, it is not explained yet |
| Several competing analogies | Pick one and stay with it |
| A definition and nothing else | There must be a chain: what happens because of what |
| No mention of where the analogy fails | Find the place and flag it |
| Re-printing the technical answer at the end | They already have it above |
| Dropping the question the original ended on | Carry it forward, or the reader understands but has no next move |
| Simplifying a fact until it is wrong | Keep numbers, names and limits exact |
