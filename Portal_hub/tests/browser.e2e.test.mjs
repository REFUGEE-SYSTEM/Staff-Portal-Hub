import test from "node:test";
import assert from "node:assert/strict";
import { chromium } from "playwright";

const baseURL = process.env.PORTAL_E2E_URL || "http://127.0.0.1:5173";

async function login(page, username, password) {
  await page.goto(baseURL + "/dashboard");
  await page.waitForURL(/\/realms\/refugee\/protocol\/openid-connect\/auth/, { timeout: 30000 });
  await page.locator("#username").fill(username);
  await page.locator("#password").fill(password);
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL(url => url.origin === new URL(baseURL).origin, { timeout: 30000 });
}

test("Keycloak login grants dashboard access only to an authorized staff user", async () => {
  const browser = await chromium.launch({ headless: true });
  const context = await browser.newContext();
  const page = await context.newPage();
  try {
    const landing = await page.goto(baseURL + "/");
    assert.equal(landing?.status(), 200, "public landing route should load");
    assert.equal(new URL(page.url()).pathname, "/", "public landing route must not redirect to SSO");
    await login(page, "staff", "staff");
    await page.goto(baseURL + "/dashboard");
    await page.getByText(/dashboard/i).first().waitFor({ timeout: 15000 });
    await page.getByText(/applications/i).first().waitFor({ timeout: 15000 });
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
    await login(page, "approver", "approver");
    await page.goto(baseURL + "/dashboard");
    await page.getByRole("alert").getByText(/access denied/i).waitFor({ timeout: 15000 });
  } finally {
    await context.close();
    await browser.close();
  }
});
