import { ShieldCheck, MapPin, LogIn, LogOut } from "lucide-react";
import { useAuth } from "../auth/AuthProvider";

export default function Header() {
  const {
    ready,
    authenticated,
    username,
    displayName,
    email,
    login,
    logout,
  } = useAuth();

  const visibleName = displayName || username;

  return (
    <header className="portal-header">
      <div className="brand-lockup">
        <div className="brand-emblem">
          <ShieldCheck size={25} />
        </div>
        <div>
          <div className="brand-title">REFUGEE MANAGEMENT SYSTEM</div>
          <div className="brand-subtitle">STAFF PORTAL</div>
        </div>
      </div>

      <div className="portal-header-actions">
        <div className="country-mark">
          <span className="country-flag"><i /><i /><i /></span>
          UGANDA <MapPin size={14} />
        </div>

        {!ready ? (
          <span className="portal-auth-status">Checking session...</span>
        ) : authenticated ? (
          <div className="portal-auth-actions">
            {visibleName && (
              <span
                className="portal-auth-user"
                title={email || username || undefined}
              >
                {visibleName}
              </span>
            )}
            <button
              type="button"
              className="portal-auth-button"
              onClick={() => void logout()}
            >
              <LogOut size={16} />
              Logout
            </button>
          </div>
        ) : (
          <button
            type="button"
            className="portal-auth-button"
            onClick={() => void login("/")}
            disabled={!ready}
          >
            <LogIn size={16} />
            Login
          </button>
        )}
      </div>
    </header>
  );
}
