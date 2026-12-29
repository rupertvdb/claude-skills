// Optional helper. PLANTED: reads three settings nobody documented.
const secret = process.env.SYNC_SECRET;
const mode = process.env["SYNC_MODE"];
const url = import.meta.env.VITE_SYNC_URL;

export function target() {
  return { url, secret, mode };
}
