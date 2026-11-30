import { handle } from "../_shared/subscription.ts";
Deno.serve(req => handle(req, false));
