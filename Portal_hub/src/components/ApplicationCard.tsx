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

      // Return to the requested internal page after Keycloak login.
      // External applications return to the portal landing page.
      const redirectPath = isInternalRoute
        ? href
        : window.location.pathname;

      void login(redirectPath);
      return;
    }

    if (!isInternalRoute && ssoSupported) {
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
      <span className={`application-icon application-icon-${title.toLowerCase().replace(/[^a-z0-9]+/g, "-")}`} aria-hidden="true">
        <Icon size={38} strokeWidth={1.8} />
      </span>
      <span className="application-title">{title}</span>
    </a>
  );
}
