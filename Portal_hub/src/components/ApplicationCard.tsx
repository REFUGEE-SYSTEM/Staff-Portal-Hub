import { useEffect, useRef, type MouseEvent } from "react";
import type { LucideIcon } from "lucide-react";
import { useAuth } from "../auth/AuthProvider";

const DOUBLE_CLICK_DELAY_MS = 220;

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
  const clickTimerRef = useRef<number | null>(null);

  const isInternalRoute = href.startsWith("/");

  const clearPendingClick = () => {
    if (clickTimerRef.current !== null) {
      window.clearTimeout(clickTimerRef.current);
      clickTimerRef.current = null;
    }
  };

  useEffect(() => clearPendingClick, []);

  const prepareNavigation = (): boolean => {
    if (!authenticated) {
      // Return to the requested internal page after Keycloak login.
      // External applications return to the portal landing page.
      const redirectPath = isInternalRoute
        ? href
        : window.location.pathname;

      void login(redirectPath);
      return false;
    }

    if (!isInternalRoute && ssoSupported) {
      void ensureValidSession();
    }

    return true;
  };

  const openInNewTab = () => {
    window.open(href, "_blank", "noopener,noreferrer");
  };

  const handleClick = (event: MouseEvent<HTMLAnchorElement>) => {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) {
      if (!prepareNavigation()) {
        event.preventDefault();
      }
      return;
    }

    event.preventDefault();

    if (!prepareNavigation()) {
      return;
    }

    if (event.detail >= 2) {
      clearPendingClick();
      return;
    }

    clearPendingClick();
    clickTimerRef.current = window.setTimeout(() => {
      clickTimerRef.current = null;
      window.location.assign(href);
    }, DOUBLE_CLICK_DELAY_MS);
  };

  const handleDoubleClick = (event: MouseEvent<HTMLAnchorElement>) => {
    event.preventDefault();
    clearPendingClick();

    if (!prepareNavigation()) {
      return;
    }

    openInNewTab();
  };

  const handleContextMenu = (event: MouseEvent<HTMLAnchorElement>) => {
    event.preventDefault();
    clearPendingClick();

    if (!prepareNavigation()) {
      return;
    }

    openInNewTab();
  };

  return (
    <a
      className="application-card"
      href={href}
      aria-label={`Open ${title}`}
      onClick={handleClick}
      onDoubleClick={handleDoubleClick}
      onContextMenu={handleContextMenu}
    >
      <span className={`application-icon application-icon-${title.toLowerCase().replace(/[^a-z0-9]+/g, "-")}`} aria-hidden="true">
        <Icon size={38} strokeWidth={1.8} />
      </span>
      <span className="application-title">{title}</span>
    </a>
  );
}
