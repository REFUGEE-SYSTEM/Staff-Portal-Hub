import Header from "../components/Header";
import WelcomeBanner from "../components/WelcomeBanner";
import ApplicationCard from "../components/ApplicationCard";
import { applications } from "../config/applications";
import { ChartNoAxesCombined, LogIn, ShieldAlert } from "lucide-react";
import { useAuth } from "../auth/AuthProvider";

export default function Home() {
  const { ready, authenticated, authError, sessionExpired, login } = useAuth();

  return (
    <main className="portal-shell">
      <Header />

      <div className="portal-main">
        <WelcomeBanner />

        {ready && !authenticated && (authError || sessionExpired) && (
          <section className="portal-login-card portal-login-card--inline" role="alert">
            <div className="portal-login-icon" aria-hidden="true">
              <ShieldAlert size={28} />
            </div>
            <h2>{sessionExpired ? "Session expired" : "Authentication error"}</h2>
            <p>{authError ?? "Please sign in through Keycloak to continue."}</p>
            <button
              type="button"
              className="portal-auth-button"
              onClick={() => void login("/")}
            >
              <LogIn size={16} />
              Sign in with Keycloak
            </button>
          </section>
        )}

        {authenticated && (
          <section className="applications-section">
            <div className="section-heading">
              <span className="section-line" />
              APPLICATIONS
              <span className="section-line" />
            </div>

            <div className="applications-grid home-grid">
              {applications.map((app) => (
                <ApplicationCard
                  key={app.id}
                  title={app.title}
                  icon={app.icon}
                  href={app.href}
                  ssoSupported={app.ssoSupported}
                />
              ))}

              <ApplicationCard
                title="Dashboard"
                icon={ChartNoAxesCombined}
                href="/dashboard"
              />
            </div>
          </section>
        )}
      </div>

      <footer className="portal-footer">
        REFUGEE MANAGEMENT SYSTEM <span /> UGANDA
      </footer>
    </main>
  );
}