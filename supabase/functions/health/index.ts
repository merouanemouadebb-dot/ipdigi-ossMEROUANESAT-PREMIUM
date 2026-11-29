Deno.serve(() => {
  return new Response(
    JSON.stringify({
      status: "ok",
      service: "MEROUANESAT PREMIUM",
      version: "1.0.0",
      timestamp: new Date().toISOString()
    }),
    {
      status: 200,
      headers: {
        "Content-Type": "application/json"
      }
    }
  );
});
