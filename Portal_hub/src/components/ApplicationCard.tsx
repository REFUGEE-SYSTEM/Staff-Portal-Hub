import type { LucideIcon } from "lucide-react";

export default function ApplicationCard({
  title,
  icon: Icon,
  href,
}: {
  title: string;
  icon: LucideIcon;
  href: string;
}) {
  return (
    <a
      className="application-card"
      href={href}
      aria-label={`Open ${title}`}
    >
      <span className="application-icon" aria-hidden="true">
        <Icon size={38} strokeWidth={1.8} />
      </span>

      <span className="application-title">{title}</span>
    </a>
  );
}
