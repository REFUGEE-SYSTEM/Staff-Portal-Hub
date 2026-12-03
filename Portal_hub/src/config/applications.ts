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
  requiredRoles: string[];
}

export const DASHBOARD_REQUIRED_ROLES = ["portal_dashboard"];

const isSsoEnabled = (value: string | undefined) => value !== "false";

export const applications: ApplicationTile[] = [
  {
    id: "intake",
    title: "Intake Form",
    icon: FilePenLine,
    href:
      import.meta.env.VITE_URL_INTAKE ||
      "http://localhost:3150/en/intake-form/refugee/new/c0000000-0000-0000-0000-000000000002",
    ssoSupported: isSsoEnabled(import.meta.env.VITE_SSO_INTAKE),
    authStatusLabel: isSsoEnabled(import.meta.env.VITE_SSO_INTAKE)
      ? "Keycloak SSO"
      : "Separate Keycloak",
    authDetails: isSsoEnabled(import.meta.env.VITE_SSO_INTAKE)
      ? "Shares centralized Keycloak SSO (refugee realm on port 8280)"
      : "Separate Keycloak login",
    requiredRoles: ["portal_intake"],
  },
  {
    id: "registry",
    title: "Registry",
    icon: Users,
    href: import.meta.env.VITE_URL_REGISTRY || "http://localhost:3150/en",
    ssoSupported: isSsoEnabled(import.meta.env.VITE_SSO_REGISTRY),
    authStatusLabel: isSsoEnabled(import.meta.env.VITE_SSO_REGISTRY)
      ? "Keycloak SSO"
      : "Separate Keycloak",
    authDetails: isSsoEnabled(import.meta.env.VITE_SSO_REGISTRY)
      ? "Shares centralized Keycloak SSO (refugee realm on port 8280)"
      : "Separate Keycloak login",
    requiredRoles: ["portal_registry"],
  },
  {
    id: "pbms",
    title: "PBMS",
    icon: ClipboardList,
    href: import.meta.env.VITE_URL_PBMS || "http://localhost:8369/web",
    ssoSupported: isSsoEnabled(import.meta.env.VITE_SSO_PBMS),
    authStatusLabel: isSsoEnabled(import.meta.env.VITE_SSO_PBMS)
      ? "Keycloak SSO"
      : "Odoo Login",
    authDetails: isSsoEnabled(import.meta.env.VITE_SSO_PBMS)
      ? "Shares centralized Keycloak SSO (refugee realm on port 8280)"
      : "Uses local Odoo login",
    requiredRoles: ["portal_pbms"],
  },
];

export const dashboardApplications: ApplicationTile[] = [
  {
    id: "registry-dashboard",
    title: "Register Dashboard",
    icon: ChartNoAxesCombined,
    href: import.meta.env.VITE_URL_REGISTRY_DASHBOARD || "http://127.0.0.1:8481",
    ssoSupported: isSsoEnabled(import.meta.env.VITE_SSO_REGISTRY_DASHBOARD),
    authStatusLabel: isSsoEnabled(import.meta.env.VITE_SSO_REGISTRY_DASHBOARD)
      ? "Keycloak SSO"
      : "No SSO Auth",
    authDetails: "Opens Refugee Registry Dashboard directly without separate login",
    requiredRoles: DASHBOARD_REQUIRED_ROLES,
  },
  {
    id: "beneficiary-dashboard",
    title: "Beneficiary Dashboard",
    icon: ChartPie,
    href: import.meta.env.VITE_URL_PBMS_DASHBOARD || "http://127.0.0.1:8482",
    ssoSupported: isSsoEnabled(import.meta.env.VITE_SSO_PBMS_DASHBOARD),
    authStatusLabel: isSsoEnabled(import.meta.env.VITE_SSO_PBMS_DASHBOARD)
      ? "Keycloak SSO"
      : "No SSO Auth",
    authDetails: "Opens PBMS Programme Dashboard directly without separate login",
    requiredRoles: DASHBOARD_REQUIRED_ROLES,
  },
  {
    id: "g2p-bridge-dashboard",
    title: "G2P Bridge",
    icon: Network,
    href:
      import.meta.env.VITE_URL_BRIDGE_DASHBOARD ||
      "http://localhost:8088/superset/dashboard/g2p-bridge-payments/",
    ssoSupported: isSsoEnabled(import.meta.env.VITE_SSO_BRIDGE_DASHBOARD),
    authStatusLabel: isSsoEnabled(import.meta.env.VITE_SSO_BRIDGE_DASHBOARD)
      ? "Keycloak SSO"
      : "Superset Login",
    authDetails: isSsoEnabled(import.meta.env.VITE_SSO_BRIDGE_DASHBOARD)
      ? "Shares centralized Keycloak SSO (refugee realm on port 8280)"
      : "Uses local Apache Superset authentication",
    requiredRoles: DASHBOARD_REQUIRED_ROLES,
  },
];
