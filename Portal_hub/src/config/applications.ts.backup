import {
  FilePenLine,
  Users,
  ClipboardList,
  ChartNoAxesCombined,
  ChartPie,
  Network,
  type LucideIcon,
} from "lucide-react";

export interface ApplicationTile {
  id: string;
  title: string;
  icon: LucideIcon;
  href: string;
  ssoSupported: boolean;
  authStatusLabel: string;
  authDetails: string;
}

const isEnvTrue = (value: string | undefined) => value === "true";

export const applications: ApplicationTile[] = [
  {
    id: "intake",
    title: "Intake Form",
    icon: FilePenLine,
    href:
      import.meta.env.VITE_URL_INTAKE ||
      "http://localhost:3150/en/intake-form/refugee/new/c0000000-0000-0000-0000-000000000002",
    ssoSupported: isEnvTrue(import.meta.env.VITE_SSO_INTAKE),
    authStatusLabel: isEnvTrue(import.meta.env.VITE_SSO_INTAKE)
      ? "Keycloak SSO"
      : "Separate Keycloak",
    authDetails: isEnvTrue(import.meta.env.VITE_SSO_INTAKE)
      ? "Shares centralized Keycloak SSO (staff realm)"
      : "Uses Registry IAM Keycloak (localhost:8280, refugee realm); separate login required until pointed to staff realm",
  },
  {
    id: "registry",
    title: "Registry",
    icon: Users,
    href: import.meta.env.VITE_URL_REGISTRY || "http://localhost:3150/en",
    ssoSupported: isEnvTrue(import.meta.env.VITE_SSO_REGISTRY),
    authStatusLabel: isEnvTrue(import.meta.env.VITE_SSO_REGISTRY)
      ? "Keycloak SSO"
      : "Separate Keycloak",
    authDetails: isEnvTrue(import.meta.env.VITE_SSO_REGISTRY)
      ? "Shares centralized Keycloak SSO (staff realm)"
      : "Uses Registry IAM Keycloak (localhost:8280, refugee realm); separate login required until pointed to staff realm",
  },
  {
    id: "pbms",
    title: "PBMS",
    icon: ClipboardList,
    href: import.meta.env.VITE_URL_PBMS || "http://localhost:8369/web",
    ssoSupported: isEnvTrue(import.meta.env.VITE_SSO_PBMS),
    authStatusLabel: isEnvTrue(import.meta.env.VITE_SSO_PBMS)
      ? "Keycloak SSO"
      : "Odoo Login",
    authDetails: isEnvTrue(import.meta.env.VITE_SSO_PBMS)
      ? "Shares centralized Keycloak SSO (staff realm)"
      : "Uses local Odoo login (auth_oauth not installed or configured for staff realm)",
  },
];

export const dashboardApplications: ApplicationTile[] = [
  {
    id: "registry-dashboard",
    title: "Register Dashboard",
    icon: ChartNoAxesCombined,
    href: import.meta.env.VITE_URL_REGISTRY_DASHBOARD || "http://127.0.0.1:8481",
    ssoSupported: isEnvTrue(import.meta.env.VITE_SSO_REGISTRY_DASHBOARD),
    authStatusLabel: isEnvTrue(import.meta.env.VITE_SSO_REGISTRY_DASHBOARD)
      ? "Keycloak SSO"
      : "No SSO Auth",
    authDetails: isEnvTrue(import.meta.env.VITE_SSO_REGISTRY_DASHBOARD)
      ? "Shares centralized Keycloak SSO (staff realm)"
      : "Static dashboard service without Keycloak OIDC integration configured",
  },
  {
    id: "beneficiary-dashboard",
    title: "Beneficiary Dashboard",
    icon: ChartPie,
    href: import.meta.env.VITE_URL_PBMS_DASHBOARD || "http://127.0.0.1:8482",
    ssoSupported: isEnvTrue(import.meta.env.VITE_SSO_PBMS_DASHBOARD),
    authStatusLabel: isEnvTrue(import.meta.env.VITE_SSO_PBMS_DASHBOARD)
      ? "Keycloak SSO"
      : "No SSO Auth",
    authDetails: isEnvTrue(import.meta.env.VITE_SSO_PBMS_DASHBOARD)
      ? "Shares centralized Keycloak SSO (staff realm)"
      : "Static dashboard service without Keycloak OIDC integration configured",
  },
  {
    id: "g2p-bridge-dashboard",
    title: "G2P Bridge",
    icon: Network,
    href:
      import.meta.env.VITE_URL_BRIDGE_DASHBOARD ||
      "http://localhost:8088/superset/dashboard/g2p-bridge-payments/",
    ssoSupported: isEnvTrue(import.meta.env.VITE_SSO_BRIDGE_DASHBOARD),
    authStatusLabel: isEnvTrue(import.meta.env.VITE_SSO_BRIDGE_DASHBOARD)
      ? "Keycloak SSO"
      : "Superset Login",
    authDetails: isEnvTrue(import.meta.env.VITE_SSO_BRIDGE_DASHBOARD)
      ? "Shares centralized Keycloak SSO (staff realm)"
      : "Uses local Apache Superset authentication (Keycloak OAuth not configured)",
  },
];
