export default function WelcomeBanner() {
  return (
    <section className="welcome-panel">
      <div className="welcome-content">
        <div className="eyebrow">
          <span>WELCOME TO</span>
          <span className="welcome-accent" />
        </div>

        <h1>Refugee Management System</h1>

        <p className="welcome-description">
          Government of Uganda <span>·</span> Staff Portal
        </p>
      </div>
    </section>
  );
}
