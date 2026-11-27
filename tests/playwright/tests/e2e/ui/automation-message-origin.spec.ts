import { expect, test } from '@playwright/test';
import { Login } from '@components/ui';

test('creates, edits, and reloads a message-origin condition', async ({
  page,
}) => {
  const login = new Login(page);
  await login.navigate();
  await login.login(
    process.env.TEST_USER_EMAIL || 'admin@chatwoot.com',
    process.env.TEST_USER_PASSWORD || 'Password123@#'
  );
  await page.waitForURL(/\/app\/accounts\/\d+\/dashboard/);
  const accountPath = new URL(page.url()).pathname.replace(/\/dashboard$/, '');
  await page.goto(`${accountPath}/settings/automation/list`);
  await page
    .getByRole('button', { name: /Create Automation|Crear automatización/i })
    .click();
  await page
    .locator('select')
    .filter({ has: page.locator('option[value=message_created]') })
    .selectOption('message_created');

  const condition = page.locator('section li').first();
  await condition.locator('button').first().click();
  await page.getByText(/^(Message origin|Origen del mensaje)$/i).click();
  await condition.locator('button').nth(2).click();
  await page.getByText(/^(WhatsApp celular|WhatsApp on the phone)$/i).click();
  await expect(condition).toContainText(
    /WhatsApp celular|WhatsApp on the phone/i
  );

  const ruleName = `Message origin QA ${Date.now()}`;
  await page
    .getByPlaceholder(/Enter rule name|nombre de regla/i)
    .fill(ruleName);
  await page
    .getByPlaceholder(/Enter rule description|descripción de la regla/i)
    .fill('Isolated integration test');
  await page.locator('section li').nth(1).locator('button').nth(1).click();
  await page
    .getByText(/^(Last Responding Agent|Último agente de respuesta)$/i)
    .click();

  const created = page.waitForResponse(
    response =>
      response.url().endsWith('/automation_rules') &&
      response.request().method() === 'POST'
  );
  await page.getByRole('button', { name: /^(Create|Crear)$/ }).click();
  expect((await created).ok()).toBe(true);

  const row = page.getByRole('row').filter({ hasText: ruleName });
  const openEditor = () => row.locator('button').nth(1).click();
  await openEditor();
  await condition.locator('button').nth(2).click();
  await page.getByText('Typebot', { exact: true }).click();
  const updated = page.waitForResponse(
    response =>
      response.url().includes('/automation_rules/') &&
      ['PATCH', 'PUT'].includes(response.request().method())
  );
  await page.getByRole('button', { name: /^(Update|Actualizar)$/ }).click();
  expect((await updated).ok()).toBe(true);
  await page.reload();
  await openEditor();
  await expect(
    condition.getByRole('button', { name: 'Typebot', exact: true })
  ).toBeVisible();
  await page.screenshot({ path: test.info().outputPath('message-origin.png') });
});
