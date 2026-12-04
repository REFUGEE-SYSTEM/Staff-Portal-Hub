# Refugee Management System — Staff Portal Hub

React + TypeScript + Vite landing page for the Refugee Management System (Uganda).

## Development

1. Ensure Keycloak is running at `http://localhost:8280` (either from the Refugee Registry stack or standalone via `docker compose -f docker-compose.keycloak.yml up -d`).
   Default local dev logins: `staff` / `staff` or `alex.carter` / `staff` (Keycloak Admin Console: `http://localhost:8280`, `admin` / `admin`).
2. Install dependencies and start the dev server on `http://localhost:5173`:
   ```bash
   npm install
   npm run dev
   ```
   Running `npm run dev` automatically provisions the `portal-hub` OIDC client, `portal_*` / `pbms_*` realm roles, and demo users from [keycloak/refugee-realm.json](keycloak/refugee-realm.json) into Keycloak (you can also run `npm run setup:sso` anytime).
3. Optionally copy `.env.example` to `.env` if you need custom Keycloak, admin credentials, or application URLs:
   ```bash
   cp .env.example .env
   ```

## Build & Lint

```bash
npm run build
npm run lint
```

## Application Tile URLs

All 6 tile URLs are configured in [src/config/applications.ts](src/config/applications.ts) and can be overridden via Vite environment variables (see [.env.example](.env.example)):

| Tile | Env Variable | Default Target |
| :--- | :--- | :--- |
| Intake Form | `VITE_URL_INTAKE` | `http://localhost:3150/en/intake-form/refugee/new/c0000000-0000-0000-0000-000000000002` |
| Registry | `VITE_URL_REGISTRY` | `http://localhost:3150/en` |
| PBMS | `VITE_URL_PBMS` | `http://localhost:8369/web` |
| G2P Bridge | `VITE_URL_BRIDGE_DASHBOARD` | `http://localhost:8483/` |
| Registry Dashboard | `VITE_URL_REGISTRY_DASHBOARD` | `http://127.0.0.1:8481` |
| PBMS Dashboard | `VITE_URL_PBMS_DASHBOARD` | `http://127.0.0.1:8482` |
