#!/usr/bin/env node
/**
 * Idempotently provisions the Keycloak realm, roles, `portal-hub` client,
 * and demo users from `keycloak/refugee-realm.json` into a running Keycloak
 * instance (e.g., the Refugee-Registry Keycloak or standalone docker-compose).
 */
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PORTAL_DIR = path.resolve(__dirname, "..");
const OPTIONAL = process.argv.includes("--optional");

function loadEnvFile(filePath, target) {
  if (!fs.existsSync(filePath)) return;
  const content = fs.readFileSync(filePath, "utf8");
  for (const rawLine of content.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith("#")) continue;
    const eqIndex = line.indexOf("=");
    if (eqIndex <= 0) continue;
    const key = line.slice(0, eqIndex).trim();
    let val = line.slice(eqIndex + 1).trim();
    if (
      (val.startsWith('"') && val.endsWith('"')) ||
      (val.startsWith("'") && val.endsWith("'"))
    ) {
      val = val.slice(1, -1);
    }
    if (!(key in target)) {
      target[key] = val;
    }
  }
}

const fileEnv = {};
loadEnvFile(path.join(PORTAL_DIR, ".env"), fileEnv);
loadEnvFile(path.join(PORTAL_DIR, ".env.example"), fileEnv);
loadEnvFile(
  path.resolve(PORTAL_DIR, "../../Refugee-Registry/.env"),
  fileEnv
);
loadEnvFile(
  path.resolve(PORTAL_DIR, "../repositories/Refugee-Registry/.env"),
  fileEnv
);

const getEnv = (key, fallback) => process.env[key] || fileEnv[key] || fallback;

const KEYCLOAK_URL = getEnv("VITE_KEYCLOAK_URL", "http://localhost:8280").replace(
  /\/+$/,
  ""
);
const REALM = getEnv("VITE_KEYCLOAK_REALM", "refugee");
const CLIENT_ID = getEnv("VITE_KEYCLOAK_CLIENT_ID", "portal-hub");
const ADMIN_USER =
  getEnv("KEYCLOAK_ADMIN", "") ||
  getEnv("REFUGEE_KEYCLOAK_ADMIN", "admin");
const ADMIN_PASSWORD =
  getEnv("KEYCLOAK_ADMIN_PASSWORD", "") ||
  getEnv("REFUGEE_KEYCLOAK_ADMIN_PASSWORD", "admin");

async function kcRequest(urlPath, { method = "GET", token, body, form } = {}) {
  const headers = {};
  let payload;
  if (token) {
    headers.Authorization = `Bearer ${token}`;
  }
  if (form) {
    headers["Content-Type"] = "application/x-www-form-urlencoded";
    payload = new URLSearchParams(form).toString();
  } else if (body !== undefined) {
    headers["Content-Type"] = "application/json";
    payload = JSON.stringify(body);
  }

  const controller = new AbortController();
  const timeoutId = setTimeout(() => controller.abort(), 5000);
  try {
    const res = await fetch(`${KEYCLOAK_URL}${urlPath}`, {
      method,
      headers,
      body: payload,
      signal: controller.signal,
    });
    const text = await res.text();
    if (!res.ok) {
      const err = new Error(
        `Keycloak ${method} ${urlPath} failed (${res.status}): ${text}`
      );
      err.status = res.status;
      throw err;
    }
    return text ? JSON.parse(text) : null;
  } finally {
    clearTimeout(timeoutId);
  }
}

async function getAdminToken() {
  const tokenResp = await kcRequest(
    "/realms/master/protocol/openid-connect/token",
    {
      method: "POST",
      form: {
        grant_type: "password",
        client_id: "admin-cli",
        username: ADMIN_USER,
        password: ADMIN_PASSWORD,
      },
    }
  );
  return tokenResp.access_token;
}

async function ensureRealm(token, realmSpec) {
  try {
    await kcRequest(`/admin/realms/${encodeURIComponent(REALM)}`, { token });
  } catch (err) {
    if (err.status !== 404) throw err;
    await kcRequest("/admin/realms", {
      method: "POST",
      token,
      body: {
        realm: REALM,
        enabled: realmSpec.enabled ?? true,
        sslRequired: realmSpec.sslRequired ?? "none",
        loginWithEmailAllowed: realmSpec.loginWithEmailAllowed ?? true,
        registrationAllowed: realmSpec.registrationAllowed ?? false,
        resetPasswordAllowed: realmSpec.resetPasswordAllowed ?? true,
      },
    });
    console.log(`[setup-sso] Created Keycloak realm "${REALM}".`);
  }
}

async function ensureRealmRoles(token, roles) {
  const existing = await kcRequest(
    `/admin/realms/${encodeURIComponent(REALM)}/roles`,
    { token }
  );
  const existingNames = new Set(existing.map((r) => r.name));
  let created = 0;

  for (const role of roles) {
    if (!role?.name || existingNames.has(role.name)) continue;
    try {
      await kcRequest(`/admin/realms/${encodeURIComponent(REALM)}/roles`, {
        method: "POST",
        token,
        body: {
          name: role.name,
          description: role.description || "",
        },
      });
      created += 1;
    } catch (err) {
      if (err.status !== 409) throw err;
    }
  }

  const allRoles = await kcRequest(
    `/admin/realms/${encodeURIComponent(REALM)}/roles`,
    { token }
  );
  return {
    created,
    roleMap: new Map(allRoles.map((r) => [r.name, r])),
  };
}

function mergeUnique(base = [], additions = []) {
  return Array.from(new Set([...(base || []), ...(additions || [])]));
}

async function ensureClient(token, clientSpec) {
  const targetClientId =
    clientSpec.clientId === "portal-hub" ? CLIENT_ID : clientSpec.clientId;
  const spec = { ...clientSpec, clientId: targetClientId };

  const found = await kcRequest(
    `/admin/realms/${encodeURIComponent(REALM)}/clients?clientId=${encodeURIComponent(targetClientId)}`,
    { token }
  );

  let clientUuid;
  if (!found || found.length === 0) {
    await kcRequest(`/admin/realms/${encodeURIComponent(REALM)}/clients`, {
      method: "POST",
      token,
      body: spec,
    });
    const createdList = await kcRequest(
      `/admin/realms/${encodeURIComponent(REALM)}/clients?clientId=${encodeURIComponent(targetClientId)}`,
      { token }
    );
    clientUuid = createdList[0].id;
    console.log(`[setup-sso] Created Keycloak client "${targetClientId}".`);
  } else {
    const existing = found[0];
    clientUuid = existing.id;
    const mergedRedirects = mergeUnique(
      existing.redirectUris,
      spec.redirectUris
    );
    const mergedOrigins = mergeUnique(existing.webOrigins, spec.webOrigins);
    const mergedAttrs = {
      ...(existing.attributes || {}),
      ...(spec.attributes || {}),
    };
    const needsUpdate =
      existing.enabled !== true ||
      existing.standardFlowEnabled !== true ||
      existing.publicClient !== spec.publicClient ||
      mergedRedirects.length !== (existing.redirectUris || []).length ||
      mergedOrigins.length !== (existing.webOrigins || []).length ||
      JSON.stringify(mergedAttrs) !== JSON.stringify(existing.attributes || {});

    if (needsUpdate) {
      await kcRequest(
        `/admin/realms/${encodeURIComponent(REALM)}/clients/${clientUuid}`,
        {
          method: "PUT",
          token,
          body: {
            ...existing,
            enabled: true,
            publicClient: spec.publicClient,
            standardFlowEnabled: spec.standardFlowEnabled,
            implicitFlowEnabled: spec.implicitFlowEnabled,
            directAccessGrantsEnabled: spec.directAccessGrantsEnabled,
            rootUrl: existing.rootUrl || spec.rootUrl,
            baseUrl: existing.baseUrl || spec.baseUrl,
            redirectUris: mergedRedirects,
            webOrigins: mergedOrigins,
            attributes: mergedAttrs,
          },
        }
      );
      console.log(`[setup-sso] Updated Keycloak client "${targetClientId}".`);
    }
  }

  // Ensure required default client scopes (especially `roles`) are attached.
  if (Array.isArray(spec.defaultClientScopes) && spec.defaultClientScopes.length > 0) {
    const [realmScopes, attachedScopes] = await Promise.all([
      kcRequest(`/admin/realms/${encodeURIComponent(REALM)}/client-scopes`, {
        token,
      }),
      kcRequest(
        `/admin/realms/${encodeURIComponent(REALM)}/clients/${clientUuid}/default-client-scopes`,
        { token }
      ),
    ]);
    const attachedNames = new Set(attachedScopes.map((s) => s.name));
    const scopeByName = new Map(realmScopes.map((s) => [s.name, s]));
    for (const scopeName of spec.defaultClientScopes) {
      const scopeObj = scopeByName.get(scopeName);
      if (scopeObj && !attachedNames.has(scopeName)) {
        await kcRequest(
          `/admin/realms/${encodeURIComponent(REALM)}/clients/${clientUuid}/default-client-scopes/${scopeObj.id}`,
          { method: "PUT", token }
        );
      }
    }
  }
}

async function ensureUsers(token, users, roleMap) {
  let createdUsers = 0;
  let assignedRoles = 0;

  for (const userSpec of users) {
    if (!userSpec?.username) continue;
    const found = await kcRequest(
      `/admin/realms/${encodeURIComponent(REALM)}/users?username=${encodeURIComponent(userSpec.username)}&exact=true`,
      { token }
    );

    let userId;
    if (!found || found.length === 0) {
      await kcRequest(`/admin/realms/${encodeURIComponent(REALM)}/users`, {
        method: "POST",
        token,
        body: {
          username: userSpec.username,
          enabled: userSpec.enabled ?? true,
          emailVerified: userSpec.emailVerified ?? true,
          firstName: userSpec.firstName || "",
          lastName: userSpec.lastName || "",
          email: userSpec.email || "",
          credentials: userSpec.credentials || [],
        },
      });
      const created = await kcRequest(
        `/admin/realms/${encodeURIComponent(REALM)}/users?username=${encodeURIComponent(userSpec.username)}&exact=true`,
        { token }
      );
      userId = created[0].id;
      createdUsers += 1;
    } else {
      userId = found[0].id;
    }

    const wantedRoles = (userSpec.realmRoles || [])
      .map((name) => roleMap.get(name))
      .filter(Boolean);
    if (wantedRoles.length === 0) continue;

    const currentMappings = await kcRequest(
      `/admin/realms/${encodeURIComponent(REALM)}/users/${userId}/role-mappings/realm`,
      { token }
    );
    const currentNames = new Set(currentMappings.map((r) => r.name));
    const missing = wantedRoles.filter((r) => !currentNames.has(r.name));
    if (missing.length > 0) {
      await kcRequest(
        `/admin/realms/${encodeURIComponent(REALM)}/users/${userId}/role-mappings/realm`,
        {
          method: "POST",
          token,
          body: missing.map((r) => ({ id: r.id, name: r.name })),
        }
      );
      assignedRoles += missing.length;
    }
  }

  return { createdUsers, assignedRoles };
}

async function isKeycloakReachable() {
  try {
    const controller = new AbortController();
    const timeoutId = setTimeout(() => controller.abort(), 2000);
    try {
      const res = await fetch(
        `${KEYCLOAK_URL}/realms/master/.well-known/openid-configuration`,
        { signal: controller.signal }
      );
      return res.ok;
    } finally {
      clearTimeout(timeoutId);
    }
  } catch {
    return false;
  }
}

async function ensureKeycloakRunning() {
  if (await isKeycloakReachable()) return;
  if (getEnv("PORTAL_AUTO_KEYCLOAK", "true") === "false") return;

  const composeFile = path.join(PORTAL_DIR, "docker-compose.keycloak.yml");
  if (!fs.existsSync(composeFile)) return;

  const targetUrl = new URL(KEYCLOAK_URL);
  if (!["localhost", "127.0.0.1"].includes(targetUrl.hostname)) return;

  try {
    console.log(
      `[setup-sso] Keycloak not reachable at ${KEYCLOAK_URL}; starting standalone container via docker-compose.keycloak.yml ...`
    );
    execFileSync(
      "docker",
      ["compose", "-f", composeFile, "up", "-d"],
      { cwd: PORTAL_DIR, stdio: "inherit" }
    );
  } catch {
    return;
  }

  const deadline = Date.now() + 40_000;
  while (Date.now() < deadline) {
    if (await isKeycloakReachable()) return;
    await new Promise((resolve) => setTimeout(resolve, 1500));
  }
}

async function main() {
  const realmFile = path.join(PORTAL_DIR, "keycloak/refugee-realm.json");
  const realmSpec = JSON.parse(fs.readFileSync(realmFile, "utf8"));

  await ensureKeycloakRunning();
  const token = await getAdminToken();
  await ensureRealm(token, realmSpec);
  const { created: createdRoles, roleMap } = await ensureRealmRoles(
    token,
    realmSpec.roles?.realm || []
  );

  for (const clientSpec of realmSpec.clients || []) {
    await ensureClient(token, clientSpec);
  }

  const { createdUsers, assignedRoles } = await ensureUsers(
    token,
    realmSpec.users || [],
    roleMap
  );

  console.log(
    `[setup-sso] Keycloak "${REALM}" ready (client="${CLIENT_ID}", rolesAdded=${createdRoles}, usersCreated=${createdUsers}, roleMappingsAdded=${assignedRoles}).`
  );
}

main().catch((err) => {
  const msg = err?.message || String(err);
  if (OPTIONAL) {
    console.warn(
      `[setup-sso] Skipped automatic Keycloak setup (${msg}). Ensure Keycloak is running at ${KEYCLOAK_URL} or run "npm run setup:sso".`
    );
    process.exit(0);
  }
  console.error(`[setup-sso] ERROR: ${msg}`);
  process.exit(1);
});
