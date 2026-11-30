Deno.serve(async (req) => {
  const reply = (data: object, status = 200) =>
    new Response(JSON.stringify(data), {
      status,
      headers: {
        "Content-Type": "application/json",
        "Cache-Control": "no-store"
      }
    });

  if (req.method !== "POST") {
    return reply({ error: "Method not allowed" }, 405);
  }

  try {
    const body = await req.json();

    const deviceId = body?.device_id;
    const activationCode = body?.activation_code;

    if (
      typeof deviceId !== "string" ||
      typeof activationCode !== "string" ||
      !deviceId.trim() ||
      !activationCode.trim() ||
      deviceId.length > 256 ||
      activationCode.length > 256
    ) {
      return reply({ error: "Invalid request" }, 400);
    }

    return reply({
      status: "not_implemented"
    }, 501);

  } catch {
    return reply({ error: "Invalid request" }, 400);
  }
});
