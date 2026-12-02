import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useState,
  type ReactNode,
} from "react";
import keycloak from "./keycloak";

export interface AuthenticatedUser {
  username: string;
  displayName: string;
  email: string;
  roles: string[];
}

interface AuthContextType {
  ready: boolean;
  authenticated: boolean;
  username: string;
  displayName: string;
  email: string;
  roles: string[];
  authError: string | null;
  sessionExpired: boolean;
  login: (redirectPath?: string) => Promise<void>;
  logout: () => Promise<void>;
  ensureValidSession: () => Promise<boolean>;
}

const EMPTY_USER: AuthenticatedUser = {
  username: "",
  displayName: "",
  email: "",
  roles: [],
};

const MISSING_KEYCLOAK_CONFIG =
  !import.meta.env.VITE_KEYCLOAK_URL ||
  !import.meta.env.VITE_KEYCLOAK_REALM ||
  !import.meta.env.VITE_KEYCLOAK_CLIENT_ID;

const IGNORED_REALM_ROLES = new Set(["offline_access", "uma_authorization"]);

function extractUserProfile(): AuthenticatedUser {
  const token = keycloak.tokenParsed as
    | (Record<string, unknown> & {
        preferred_username?: unknown;
        name?: unknown;
        given_name?: unknown;
        family_name?: unknown;
        email?: unknown;
        realm_access?: { roles?: unknown };
        resource_access?: Record<string, { roles?: unknown }>;
      })
    | undefined;

  if (!token) {
    return EMPTY_USER;
  }

  const username =
    typeof token.preferred_username === "string"
      ? token.preferred_username.trim()
      : "";
  const fullName =
    typeof token.name === "string" ? token.name.trim() : "";
  const composedName = [token.given_name, token.family_name]
    .filter(
      (part): part is string =>
        typeof part === "string" && part.trim().length > 0
    )
    .map((part) => part.trim())
    .join(" ");
  const email =
    typeof token.email === "string" ? token.email.trim() : "";
  const displayName = fullName || composedName || username || email;

  const collectedRoles = new Set<string>();
  const realmRoles = token.realm_access?.roles;
  if (Array.isArray(realmRoles)) {
    for (const role of realmRoles) {
      if (typeof role === "string" && !IGNORED_REALM_ROLES.has(role)) {
        collectedRoles.add(role);
      }
    }
  }

  const clientId =
    keycloak.clientId || import.meta.env.VITE_KEYCLOAK_CLIENT_ID;
  const clientRoles =
    typeof clientId === "string"
      ? token.resource_access?.[clientId]?.roles
      : undefined;
  if (Array.isArray(clientRoles)) {
    for (const role of clientRoles) {
      if (typeof role === "string" && !IGNORED_REALM_ROLES.has(role)) {
        collectedRoles.add(role);
      }
    }
  }

  return {
    username,
    displayName,
    email,
    roles: Array.from(collectedRoles).sort((a, b) => a.localeCompare(b)),
  };
}

const AuthContext = createContext<AuthContextType | undefined>(undefined);

// Share initialization between React StrictMode development mounts.
let initialization: Promise<boolean> | undefined;

export function AuthProvider({ children }: { children: ReactNode }) {
  const [ready, setReady] = useState(MISSING_KEYCLOAK_CONFIG);
  const [authenticated, setAuthenticated] = useState(false);
  const [user, setUser] = useState<AuthenticatedUser>(EMPTY_USER);
  const [authError, setAuthError] = useState<string | null>(
    MISSING_KEYCLOAK_CONFIG
      ? "Keycloak configuration is incomplete. Check environment settings."
      : null
  );
  const [sessionExpired, setSessionExpired] = useState(false);

  const syncProfile = useCallback(() => {
    setUser(extractUserProfile());
  }, []);

  const resetSession = useCallback(() => {
    setAuthenticated(false);
    setUser(EMPTY_USER);
  }, []);

  useEffect(() => {
    if (MISSING_KEYCLOAK_CONFIG) {
      return;
    }

    let mounted = true;

    keycloak.onAuthSuccess = () => {
      if (!mounted) return;
      setAuthenticated(true);
      setAuthError(null);
      setSessionExpired(false);
      syncProfile();
    };

    keycloak.onAuthRefreshSuccess = () => {
      if (!mounted) return;
      setAuthenticated(true);
      setAuthError(null);
      setSessionExpired(false);
      syncProfile();
    };

    keycloak.onAuthError = () => {
      if (!mounted) return;
      console.error("Keycloak authentication failed.");
      resetSession();
      setAuthError(
        "Keycloak authentication failed. Please try signing in again."
      );
      setReady(true);
    };

    keycloak.onAuthRefreshError = () => {
      if (!mounted) return;
      console.error("Keycloak session refresh failed.");
      resetSession();
      setSessionExpired(true);
      setAuthError(
        "Your SSO session has expired. Please sign in again through Keycloak."
      );
    };

    keycloak.onAuthLogout = () => {
      if (!mounted) return;
      resetSession();
      setAuthError(null);
    };

    keycloak.onTokenExpired = () => {
      void keycloak
        .updateToken(30)
        .then((refreshed) => {
          if (!mounted) return;
          if (refreshed) {
            syncProfile();
          }
        })
        .catch(() => {
          if (!mounted) return;
          resetSession();
          setSessionExpired(true);
          setAuthError(
            "Your SSO session has expired. Please sign in again through Keycloak."
          );
        });
    };

    initialization ??= keycloak.init({
      onLoad: "check-sso",
      pkceMethod: "S256",
      checkLoginIframe: false,
    });

    initialization
      .then((isAuthenticated) => {
        if (!mounted) return;

        setAuthenticated(isAuthenticated);
        if (isAuthenticated) {
          setUser(extractUserProfile());
          setAuthError(null);
          setSessionExpired(false);
        } else {
          resetSession();
        }
        setReady(true);
      })
      .catch(() => {
        console.error("Keycloak initialization failed.");
        if (!mounted) return;
        resetSession();
        setAuthError(
          "Unable to reach Keycloak SSO at this time. Please retry sign-in."
        );
        setReady(true);
      });

    return () => {
      mounted = false;
    };
  }, [resetSession, syncProfile]);

  useEffect(() => {
    if (!authenticated) {
      return;
    }

    const intervalId = window.setInterval(() => {
      if (!keycloak.authenticated) {
        return;
      }

      void keycloak
        .updateToken(60)
        .then((refreshed) => {
          if (refreshed) {
            syncProfile();
          }
        })
        .catch(() => {
          resetSession();
          setSessionExpired(true);
          setAuthError(
            "Your SSO session has expired. Please sign in again through Keycloak."
          );
        });
    }, 30_000);

    const handleVisibilityChange = () => {
      if (document.visibilityState === "visible") {
        void keycloak
          .updateToken(30)
          .then((refreshed) => {
            if (refreshed) {
              syncProfile();
            }
          })
          .catch(() => {
            resetSession();
            setSessionExpired(true);
            setAuthError(
              "Your SSO session has expired. Please sign in again through Keycloak."
            );
          });
      }
    };

    document.addEventListener("visibilitychange", handleVisibilityChange);

    return () => {
      window.clearInterval(intervalId);
      document.removeEventListener("visibilitychange", handleVisibilityChange);
    };
  }, [authenticated, resetSession, syncProfile]);

  const login = useCallback(async (redirectPath?: string) => {
    setAuthError(null);
    setSessionExpired(false);
    const targetPath = redirectPath ?? window.location.pathname;
    try {
      await keycloak.login({
        redirectUri: window.location.origin + targetPath,
      });
    } catch {
      console.error("Keycloak login redirect failed.");
      setAuthError(
        "Unable to redirect to Keycloak login. Please check that Keycloak is running."
      );
    }
  }, []);

  const logout = useCallback(async () => {
    resetSession();
    setAuthError(null);
    setSessionExpired(false);
    try {
      await keycloak.logout({
        redirectUri: window.location.origin + "/",
      });
    } catch {
      console.error("Keycloak logout failed.");
      setAuthError("Unable to complete Keycloak logout cleanly.");
    }
  }, [resetSession]);

  const ensureValidSession = useCallback(async () => {
    if (!keycloak.authenticated) {
      resetSession();
      setSessionExpired(true);
      setAuthError(
        "Your SSO session has expired. Please sign in again through Keycloak."
      );
      return false;
    }

    try {
      const refreshed = await keycloak.updateToken(30);
      if (refreshed) {
        syncProfile();
      }
      return true;
    } catch {
      resetSession();
      setSessionExpired(true);
      setAuthError(
        "Your SSO session has expired. Please sign in again through Keycloak."
      );
      return false;
    }
  }, [resetSession, syncProfile]);

  return (
    <AuthContext.Provider
      value={{
        ready,
        authenticated,
        username: user.username,
        displayName: user.displayName,
        email: user.email,
        roles: user.roles,
        authError,
        sessionExpired,
        login,
        logout,
        ensureValidSession,
      }}
    >
      {children}
    </AuthContext.Provider>
  );
}

export function useAuth() {
  const context = useContext(AuthContext);

  if (!context) {
    throw new Error("useAuth must be used inside AuthProvider");
  }

  return context;
}
