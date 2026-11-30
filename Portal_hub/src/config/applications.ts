import {
  FilePenLine,
  Users,
  ClipboardList,
  Network,
  ChartNoAxesCombined,
  ChartPie,
  type LucideIcon,
} from "lucide-react";

export interface ApplicationTile {
  id: string;
  title: string;
  icon: LucideIcon;
  href: string;
}

export const applications: ApplicationTile[] = [
  {
    id: "intake",
    title: "Intake Form",
    icon: FilePenLine,
    href:
      import.meta.env.VITE_URL_INTAKE ||
      "http://localhost:3150/en/intake-form/refugee/new/c0000000-0000-0000-0000-000000000002",
  },
  {
    id: "registry",
    title: "Registry",
    icon: Users,
    href:
      import.meta.env.VITE_URL_REGISTRY ||
      "http://localhost:3150/en/register/refugee",
  },
  {
    id: "pbms",
    title: "PBMS",
    icon: ClipboardList,
    href: import.meta.env.VITE_URL_PBMS || "http://localhost:8369/web",
  },
  {
    id: "bridge",
    title: "G2P Bridge",
    icon: Network,
    href:
      import.meta.env.VITE_URL_BRIDGE_DASHBOARD ||
      "http://localhost:8088/superset/dashboard/g2p-bridge-payments/",
  },
  {
    id: "registry-dashboard",
    title: "Registry Dashboard",
    icon: ChartNoAxesCombined,
    href: import.meta.env.VITE_URL_REGISTRY_DASHBOARD || "http://127.0.0.1:8481",
  },
  {
    id: "pbms-dashboard",
    title: "PBMS Dashboard",
    icon: ChartPie,
    href: import.meta.env.VITE_URL_PBMS_DASHBOARD || "http://127.0.0.1:8482",
  },
];
