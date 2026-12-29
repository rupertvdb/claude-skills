// Optional helper: pushes notes to a sync service you run yourself.
const url = process.env.NOTES_API_URL;
const token = process.env["NOTES_TOKEN"];
const mode = import.meta.env.MODE;

export function target() {
  return { url, token, mode };
}
