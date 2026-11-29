import { expect, test } from '@playwright/test';
import { addBatch, onboardShop, trackErrors } from './support';

test('swaps surplus listing, group-buy tabs, notification bell drawer, and admin RBAC guard', async ({
  page,
}) => {
  const errors = trackErrors(page);
  await onboardShop(page, 'Lakshmi Kirana');
  await addBatch(page, 'parle g', 10, 5);

  // 1. Navigate to Peer Swap Marketplace and verify tabs + surplus listing flow
  await page.getByRole('link', { name: 'Swaps' }).click();
  await page.waitForURL('**/swaps');
  await expect(page.getByRole('heading', { name: 'Peer swap marketplace' })).toBeVisible();

  await page.getByRole('tab', { name: /My surplus/i }).click();
  const listBtn = page.getByRole('button', { name: 'List for swap' }).first();
  if (await listBtn.isVisible()) {
    await listBtn.click();
    await expect(page.getByRole('status').filter({ hasText: /Listed/i })).toBeVisible();
  }

  await page.getByRole('tab', { name: /Offers & swaps/i }).click();
  await expect(page.getByRole('heading', { name: 'Swap offers' })).toBeVisible();

  // 2. Navigate to Distributor Group Buy and switch between Windows & Allocations tabs
  await page.getByRole('link', { name: 'Group buy' }).click();
  await page.waitForURL('**/groupbuy');
  await expect(page.getByRole('heading', { name: 'Distributor group buy' })).toBeVisible();
  await page.getByRole('tab', { name: /My allocations/i }).click();
  await expect(page.getByRole('heading', { name: 'Confirmed allocations' })).toBeVisible();

  // 3. Open and close the live Notification Bell drawer
  await page.getByRole('button', { name: /Notifications \(/i }).click();
  await expect(page.getByRole('dialog', { name: 'Alerts' })).toBeVisible();
  await page.getByRole('button', { name: 'Close alerts' }).click();
  await expect(page.getByRole('dialog', { name: 'Alerts' })).toBeHidden();

  // 4. Non-admin shop owner attempting to open /admin is redirected back to /inventory
  await page.goto('/admin');
  await page.waitForURL('**/inventory');

  expect(errors).toEqual([]);
});
