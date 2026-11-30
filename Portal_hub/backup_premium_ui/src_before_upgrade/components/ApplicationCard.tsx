import type { LucideIcon } from "lucide-react";

interface Props {
  title: string;
  icon: LucideIcon;
  onClick: () => void;
}

export default function ApplicationCard({
  title,
  icon: Icon,
  onClick,
}: Props) {
  return (
    <button
      className="application-card"
      onClick={onClick}
      type="button"
      aria-label={title}
    >
      <div className="card-icon">
        <Icon size={34} strokeWidth={1.7} />
      </div>

      <h2>{title}</h2>
    </button>
  );
}
