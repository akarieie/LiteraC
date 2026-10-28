import { createGateway } from "./gateway.ts";
import { backend } from "./backend.ts";

function required(name: string) {
  const value = Deno.env.get(name);
  if (!value) throw Error(`Missing ${name}`);
  return value;
}
Deno.serve(
  createGateway(
    backend({
      url: required("SUPABASE_URL"),
      serviceKey: required("SUPABASE_SERVICE_ROLE_KEY"),
      firebaseProject: required("FIREBASE_PROJECT_ID"),
      cleanupSecret: required("RECORDING_CLEANUP_SECRET"),
    }),
  ),
);
