import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

const read = (path) => readFile(new URL(path, import.meta.url), "utf8");

test("portal protects dashboard route and leaves landing page public", async () => {
  const app = await read("../src/App.tsx");
  assert.match(app, /Public landing page does not require authentication/);
  assert.match(app, /if \(isDashboard && !authenticated\)/);
  assert.match(app, /if \(isDashboard && !hasAnyRole\(DASHBOARD_REQUIRED_ROLES\)\)/);
  assert.match(app, /Access denied/);
});

test("Keycloak uses authorization code flow with PKCE S256", async () => {
  const auth = await read("../src/auth/AuthProvider.tsx");
  assert.match(auth, /onLoad: "login-required"/);
  assert.match(auth, /pkceMethod: "S256"/);
  assert.match(auth, /ensureValidSession/);
  assert.match(auth, /onTokenExpired/);
  assert.match(auth, /onAuthRefreshError/);
});

test("application catalog defines unique IDs and role-based access", async () => {
  const config = await read("../src/config/applications.ts");
  const ids = [...config.matchAll(/id: "([^"]+)"/g)].map((m) => m[1]);
  assert.ok(ids.length >= 6, "expected all six portal application tiles");
  assert.equal(new Set(ids).size, ids.length, "application tile IDs must be unique");
  for (const role of ["portal_intake", "portal_registry", "portal_pbms"]) {
    assert.ok(config.includes(role), `missing application role ${role}`);
  }
  assert.match(config, /DASHBOARD_REQUIRED_ROLES = \["portal_dashboard"\]/);
});
