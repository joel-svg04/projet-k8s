// Mini application de démo : affiche le pod qui répond et enregistre chaque visite en base PostgreSQL.
const http = require("http");
const os = require("os");
const { Pool } = require("pg");

const POD = process.env.POD_NAME || os.hostname();
const pool = new Pool({
  host: process.env.DB_HOST,
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  database: process.env.DB_NAME,
  port: 5432,
});

let ready = false;

async function initDb() {
  for (;;) {
    try {
      await pool.query(`CREATE TABLE IF NOT EXISTS visites (
        id SERIAL PRIMARY KEY,
        pod TEXT NOT NULL,
        date TIMESTAMPTZ NOT NULL DEFAULT now())`);
      ready = true;
      console.log("Base de données prête");
      return;
    } catch (e) {
      console.log("Base pas encore joignable, nouvel essai dans 3 s :", e.message);
      await new Promise((r) => setTimeout(r, 3000));
    }
  }
}

const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

http
  .createServer(async (req, res) => {
    if (req.url === "/healthz") {
      res.writeHead(ready ? 200 : 503);
      return res.end(ready ? "ok" : "db not ready");
    }
    if (req.url !== "/") {
      res.writeHead(404);
      return res.end();
    }
    try {
      await pool.query("INSERT INTO visites (pod) VALUES ($1)", [POD]);
      const total = (await pool.query("SELECT count(*) AS n FROM visites")).rows[0].n;
      const parPod = (await pool.query("SELECT pod, count(*) AS n FROM visites GROUP BY pod ORDER BY pod")).rows;
      const lignes = parPod.map((r) => `<tr><td>${esc(r.pod)}</td><td>${r.n}</td></tr>`).join("");
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8", "X-Pod": POD });
      res.end(`<!doctype html><html lang="fr"><head><meta charset="utf-8"><title>Projet K8s</title>
<style>body{font-family:system-ui,sans-serif;max-width:640px;margin:3rem auto;padding:0 1rem}
.pod{font-size:1.6rem;font-weight:700;color:#0a66c2}table{border-collapse:collapse;width:100%}
td,th{border:1px solid #ccc;padding:.4rem .6rem;text-align:left}</style></head><body>
<h1>Projet Kubernetes sur Google Cloud (GKE)</h1>
<p>Cette page a été servie par le pod :</p><p class="pod">${esc(POD)}</p>
<p>Nombre total de visites enregistrées en base : <strong>${total}</strong></p>
<h2>Visites par pod</h2><table><tr><th>Pod</th><th>Visites</th></tr>${lignes}</table>
<p><small>Rechargez la page : avec le load balancer, le pod qui répond change.</small></p>
</body></html>`);
    } catch (e) {
      res.writeHead(500, { "Content-Type": "text/plain; charset=utf-8" });
      res.end("Erreur base de données : " + e.message);
    }
  })
  .listen(3000, () => console.log(`App démarrée sur le pod ${POD}, port 3000`));

initDb();
