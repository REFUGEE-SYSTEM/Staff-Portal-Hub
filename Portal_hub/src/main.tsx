import "./bold-headings.js";
import "./bold-headings.css";
import "./portal-polish.css";
import { StrictMode } from "react";
import { createRoot } from "react-dom/client";

import "./styles/uganda-background.css";
import "./styles/global.css";
import "./index.css";
import "./styles/blue-theme.css";


import App from "./App";
import { AuthProvider } from "./auth/AuthProvider";

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <AuthProvider>
      <App />
    </AuthProvider>
  </StrictMode>
);
