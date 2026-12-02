import Header from "../components/Header";
import WelcomeBanner from "../components/WelcomeBanner";
import ApplicationCard from "../components/ApplicationCard";
import { applications } from "../config/applications";
import { ChartNoAxesCombined } from "lucide-react";

export default function Home() {
  return (
    <main className="portal-shell">
      <Header />

      <div className="portal-main">
        <WelcomeBanner />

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
      </div>

      <footer className="portal-footer">
        REFUGEE MANAGEMENT SYSTEM <span /> UGANDA
      </footer>
    </main>
  );
}
