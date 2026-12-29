// Gestion des comptes, réservée aux administrateurs actifs.
// Actions : creer | mot_de_passe | modifier (rôle, actif). Un administrateur ne modifie pas son propre compte ici.
// mdp_provisoire : l'application impose un nouveau mot de passe à la connexion suivante.
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "Méthode non autorisée" }, 405);
  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });

  const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  const { data: qui, error: e1 } = await sb.auth.getUser(token);
  if (e1 || !qui?.user) return json({ error: "Session expirée, reconnecte-toi" }, 401);
  const { data: moi } = await sb.from("da_profils").select("role,actif").eq("user_id", qui.user.id).maybeSingle();
  if (!moi || !moi.actif || moi.role !== "admin") return json({ error: "Réservé à l'administrateur" }, 403);

  let b: Record<string, unknown>;
  try { b = await req.json(); } catch { return json({ error: "Requête invalide" }, 400); }
  const role = b.role === "admin" ? "admin" : "membre";
  const mdp = String(b.mot_de_passe || "");

  if (b.action === "creer") {
    const email = String(b.email || "").trim().toLowerCase(), nom = String(b.nom || "").trim();
    if (!nom || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return json({ error: "Nom et adresse mail valides obligatoires" }, 400);
    if (mdp.length < 10) return json({ error: "Mot de passe trop court (10 caractères minimum)" }, 400);
    const { data, error } = await sb.auth.admin.createUser({ email, password: mdp, email_confirm: true, user_metadata: { mdp_provisoire: true } });
    if (error) return json({ error: /already/i.test(error.message) ? "Cette adresse a déjà un compte" : "Le compte n'a pas pu être créé" }, 400);
    const { error: e2 } = await sb.from("da_profils").insert({ user_id: data.user.id, email, nom, role });
    if (e2) { await sb.auth.admin.deleteUser(data.user.id); return json({ error: "Le compte n'a pas pu être créé" }, 500); }
    return json({ ok: true });
  }

  const id = String(b.user_id || "");
  if (!id) return json({ error: "Compte manquant" }, 400);
  if (id === qui.user.id) return json({ error: "Ton propre compte ne se modifie pas ici" }, 400);
  const { data: vise } = await sb.from("da_profils").select("user_id").eq("user_id", id).maybeSingle();
  if (!vise) return json({ error: "Compte introuvable" }, 404);

  if (b.action === "mot_de_passe") {
    if (mdp.length < 10) return json({ error: "Mot de passe trop court (10 caractères minimum)" }, 400);
    const { error } = await sb.auth.admin.updateUserById(id, { password: mdp, user_metadata: { mdp_provisoire: true } });
    return error ? json({ error: "Le mot de passe n'a pas pu être changé" }, 500) : json({ ok: true });
  }
  if (b.action === "modifier") {
    if (typeof b.actif !== "boolean") return json({ error: "Requête invalide" }, 400);
    const { error } = await sb.from("da_profils").update({ role, actif: b.actif }).eq("user_id", id);
    return error ? json({ error: "Le compte n'a pas pu être modifié" }, 500) : json({ ok: true });
  }
  return json({ error: "Action inconnue" }, 400);
});
