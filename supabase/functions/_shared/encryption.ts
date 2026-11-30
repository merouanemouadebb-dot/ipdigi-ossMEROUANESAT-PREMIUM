function toHex(bytes: Uint8Array): string {
  return Array.from(bytes)
    .map(b => b.toString(16).padStart(2, "0"))
    .join("");
}

function fromHex(hex: string): Uint8Array {
  if (!/^(?:[0-9a-fA-F]{2})+$/.test(hex))
    throw new Error("Invalid hex");

  return Uint8Array.from(
    hex.match(/.{2}/g)!,
    b => parseInt(b, 16)
  );
}

async function getKey() {
  const hex = Deno.env.get("SERVER_ENCRYPTION_KEY");

  if (!hex || !/^[0-9a-fA-F]{64}$/.test(hex))
    throw new Error("Invalid encryption key");

  return crypto.subtle.importKey(
    "raw",
    fromHex(hex),
    "AES-GCM",
    false,
    ["encrypt", "decrypt"]
  );
}

export async function encrypt(data: unknown) {
  const key = await getKey();
  const iv = crypto.getRandomValues(new Uint8Array(12));

  const encrypted = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv },
    key,
    new TextEncoder().encode(JSON.stringify(data))
  );

  return toHex(iv) + ":" +
    toHex(new Uint8Array(encrypted));
}

export async function decrypt(value: string) {
  const parts = value.split(":");

  if (parts.length !== 2 || parts[0].length !== 24)
    throw new Error("Invalid encrypted data");

  const key = await getKey();

  const decrypted = await crypto.subtle.decrypt(
    { name: "AES-GCM", iv: fromHex(parts[0]) },
    key,
    fromHex(parts[1])
  );

  return JSON.parse(
    new TextDecoder().decode(decrypted)
  );
}
