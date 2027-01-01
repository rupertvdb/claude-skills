// Optional helper: the sync target for the web page.
const secret = process.env.SYNC_SECRET;
const mode = process.env["SYNC_MODE"];
const url = import.meta.env.VITE_SYNC_URL;

export function target() {
  return { url, secret, mode };
}
