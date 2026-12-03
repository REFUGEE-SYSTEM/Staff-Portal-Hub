import Header from "../components/Header";
import WelcomeBanner from "../components/WelcomeBanner";
import ApplicationCard from "../components/ApplicationCard";
import { useAuth } from "../auth/AuthProvider";
import { dashboardApplications } from "../config/applications";
import { ArrowLeft } from "lucide-react";

export default function DashboardSelection() {
  const { hasAnyRole } = useAuth();
  const visibleDashboards = dashboardApplications.filter((app) =>
    hasAnyRole(app.requiredRoles)
  );

  return (
    <main className="portal-shell dashboard-page">
      <Header />

      <div className="portal-main">
        <WelcomeBanner />

        <section className="applications-section dashboard-selection-section">
          <div className="section-heading">
            <span className="section-line" />
            DASHBOARDS
            <span className="section-line" />
          </div>

          <div className="applications-grid dashboard-grid">
            {visibleDashboards.map((app) => (
              <ApplicationCard
                key={app.id}
                title={app.title}
                icon={app.icon}
                href={app.href}
                ssoSupported={app.ssoSupported}
              />
            ))}
          </div>

          <button
            type="button"
            className="dashboard-back"
            onClick={() => {
              window.location.href = "/";
            }}
          >
            <ArrowLeft size={17} />
            <span>Back to Applications</span>
          </button>
        </section>
      </div>

      <footer className="portal-footer">
        REFUGEE MANAGEMENT SYSTEM <span /> UGANDA
      </footer>
    </main>
  );
}
