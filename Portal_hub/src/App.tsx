import { ArrowLeft, LogIn, ShieldAlert } from "lucide-react";
import Home from "./pages/Home";
import DashboardSelection from "./pages/DashboardSelection";
import { useAuth } from "./auth/AuthProvider";
import { DASHBOARD_REQUIRED_ROLES } from "./config/applications";

export default function App() {
  const {
    ready,
    authenticated,
    authError,
    sessionExpired,
    login,
    hasAnyRole,
  } = useAuth();

  const isDashboard =
    window.location.pathname.replace(/\/+$/, "") === "/dashboard";

  // Public landing page does not require authentication.
  // Dashboard remains protected.
  if (isDashboard && !ready) {
    return (
      <main className="portal-shell">
        <div className="portal-main portal-login-required">
          <div className="portal-login-card">
            <h2>Connecting to secure login...</h2>
            <p>Please wait while Keycloak authenticates your session.</p>
          </div>
        </div>
      </main>
    );
  }

  if (isDashboard && !authenticated) {
    const isErrorState = Boolean(authError || sessionExpired);

    return (
      <main className="portal-shell">
        <div className="portal-main portal-login-required">
          <div className="portal-login-card" role="alert">
            <div className="portal-login-icon" aria-hidden="true">
              {isErrorState ? (
                <ShieldAlert size={28} />
              ) : (
                <LogIn size={28} />
              )}
            </div>

            <h2>
              {sessionExpired
                ? "Session expired"
                : authError
                  ? "Authentication error"
                  : "Sign in required"}
            </h2>

            <p>
              {authError ??
                "Please sign in through Keycloak to access the Staff Portal."}
            </p>

            <button
              type="button"
              className="portal-auth-button"
              onClick={() => void login("/dashboard")}
            >
              <LogIn size={16} />
              Sign in with Keycloak
            </button>
          </div>
        </div>
      </main>
    );
  }

  if (isDashboard && !hasAnyRole(DASHBOARD_REQUIRED_ROLES)) {
    return (
      <main className="portal-shell">
        <div className="portal-main portal-login-required">
          <div className="portal-login-card" role="alert">
            <div className="portal-login-icon" aria-hidden="true">
              <ShieldAlert size={28} />
            </div>
            <h2>Access denied</h2>
            <p>
              You do not have permission to access the Dashboard applications.
            </p>
            <button
              type="button"
              className="portal-auth-button"
              onClick={() => {
                window.location.href = "/";
              }}
            >
              <ArrowLeft size={16} />
              Back to Applications
            </button>
          </div>
        </div>
      </main>
    );
  }

  return isDashboard ? <DashboardSelection /> : <Home />;
}
