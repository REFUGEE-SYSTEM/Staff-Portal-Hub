import Keycloak from "keycloak-js";

export const keycloakConfig = {
  url: import.meta.env.VITE_KEYCLOAK_URL || "http://localhost:8280",
  realm: import.meta.env.VITE_KEYCLOAK_REALM || "refugee",
  clientId: import.meta.env.VITE_KEYCLOAK_CLIENT_ID || "portal-hub",
};

const keycloak = new Keycloak(keycloakConfig);

export default keycloak;
