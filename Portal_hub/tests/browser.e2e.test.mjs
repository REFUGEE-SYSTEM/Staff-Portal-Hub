import test from "node:test";
import assert from "node:assert/strict";
import { chromium } from "playwright";

const baseURL = process.env.PORTAL_E2E_URL || "http://127.0.0.1:5173";

async function login(page, username, password) {
  await page.goto(new URL("/dashboard", baseURL).toString());
  await page.waitForURL(
    /\/realms\/refugee\/protocol\/openid-connect\/auth/,
    { timeout: 30000 },
  );
  await page.locator("#username").fill(username);
  await page.locator("#password").fill(password);
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL(
    (url) => url.origin === new URL(baseURL).origin,
    { timeout: 30000 },
  );
  // The callback can initially land on "/" depending on Keycloak's saved state.
  await page.goto(new URL("/dashboard", baseURL).toString());
}

test("Keycloak login grants dashboard access only to an authorized staff user", async () => {
  const browser = await chromium.launch({ headless: true });
  const context = await browser.newContext();
  const page = await context.newPage();
  try {
    await login(page, "staff", "staff");
    const dashboard = page.locator(".dashboard-selection-section");
    await dashboard.waitFor({ state: "visible", timeout: 20000 });
    const cards = dashboard.locator(".dashboard-grid > *");
    await page.waitForFunction(
      () => document.querySelectorAll(".dashboard-grid > *").length > 0,
      { timeout: 15000 },
    );
    assert.ok(await cards.count() > 0, "authorized staff should see dashboard application cards");
  } finally {
    await context.close();
    await browser.close();
  }
});

test("Keycloak user without dashboard role is denied", async () => {
  const browser = await chromium.launch({ headless: true });
  const context = await browser.newContext();
  const page = await context.newPage();
  try {
    await login(page, "alex.carter", "staff");
    await page.getByRole("alert").getByText(/access denied/i).waitFor({
      state: "visible",
      timeout: 15000,
    });
  } finally {
    await context.close();
    await browser.close();
  }
});
