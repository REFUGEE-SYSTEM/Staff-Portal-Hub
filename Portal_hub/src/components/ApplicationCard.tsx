import type { MouseEvent } from "react";
import type { LucideIcon } from "lucide-react";
import { useAuth } from "../auth/AuthProvider";

export default function ApplicationCard({
  title,
  icon: Icon,
  href,
  ssoSupported,
}: {
  title: string;
  icon: LucideIcon;
  href: string;
  ssoSupported?: boolean;
}) {
  const { authenticated, ensureValidSession, login } = useAuth();
  const isInternalRoute = href.startsWith("/");

  const handleClick = (event: MouseEvent<HTMLAnchorElement>) => {
    if (!authenticated) {
      event.preventDefault();
      void login(window.location.pathname);
      return;
    }

    if (!isInternalRoute && ssoSupported) {
      // Refresh token silently in the background if nearing expiry; never attach tokens to links.
      void ensureValidSession();
    }
  };

  return (
    <a
      className="application-card"
      href={href}
      target={isInternalRoute ? undefined : "_blank"}
      rel={isInternalRoute ? undefined : "noopener noreferrer"}
      aria-label={`Open ${title}`}
      onClick={handleClick}
    >
      <span className="application-icon" aria-hidden="true">
        <Icon size={38} strokeWidth={1.8} />
      </span>

      <span className="application-title">{title}</span>

    </a>
  );
}
