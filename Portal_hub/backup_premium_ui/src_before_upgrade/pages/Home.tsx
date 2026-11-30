import Header from "../components/Header";
import WelcomeBanner from "../components/WelcomeBanner";
import ApplicationCard from "../components/ApplicationCard";
import { applications } from "../config/applications";

export default function Home() {
  return (
    <div className="page">
      <Header />

      <main className="main-content">
        <WelcomeBanner />

        <section className="applications-section">
          <div className="application-grid">
            {applications.map((app) => (
              <ApplicationCard
                key={app.id}
                title={app.title}
                icon={app.icon}
                onClick={() => console.info(`${app.title}: Phase 2 integration`)}
              />
            ))}
          </div>
        </section>
      </main>
    </div>
  );
}
