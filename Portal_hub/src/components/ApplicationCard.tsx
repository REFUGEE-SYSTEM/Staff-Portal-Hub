import type { LucideIcon } from "lucide-react";

export default function ApplicationCard({
  title,
  icon: Icon,
  onClick,
}: {
  title: string;
  icon: LucideIcon;
  onClick?: () => void;
}) {
  return (
    <button
      className="application-card"
      onClick={onClick}
      type="button"
      aria-label={title}
    >
      <span className="application-icon">
        <Icon size={38} strokeWidth={1.8} />
      </span>

      <span className="application-title">{title}</span>
    </button>
  );
}
