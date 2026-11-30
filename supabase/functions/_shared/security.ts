export function generateCode(): string {
  const bytes = crypto.getRandomValues(
    new Uint8Array(16)
  );
  const hex = Array.from(bytes)
    .map(b => b.toString(16).padStart(2, "0"))
    .join("").toUpperCase();

  return "MR-" + hex.match(/.{1,8}/g)!.join("-");
}

export async function hashCode(code: string) {
  const normalized = code.trim().toUpperCase();
  const data = new TextEncoder().encode(normalized);
  const hash = await crypto.subtle.digest(
    "SHA-256", data
  );
  return Array.from(new Uint8Array(hash))
    .map(b => b.toString(16).padStart(2, "0"))
    .join("");
}
