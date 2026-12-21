/**
 * Castiron Recipe Clipper — Background Service Worker Script
 *
 * Handles storage of settings (Sync API Endpoint, Auth Token, Household ID)
 * and dispatches recipe mutations directly to the Castiron Edge API (`POST /api/sync`).
 */

const DEFAULT_CONFIG = {
  syncUrl: 'https://castironapp.vercel.app/api/sync',
  authToken: '',
  householdId: 'default-household',
};

// Ensure default storage keys exist
chrome.runtime.onInstalled.addListener(() => {
  chrome.storage.sync.get(['syncUrl', 'authToken', 'householdId'], (stored) => {
    chrome.storage.sync.set({
      syncUrl: stored.syncUrl || DEFAULT_CONFIG.syncUrl,
      authToken: stored.authToken || DEFAULT_CONFIG.authToken,
      householdId: stored.householdId || DEFAULT_CONFIG.householdId,
    });
  });
});

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (message.action === 'GET_CONFIG') {
    chrome.storage.sync.get(['syncUrl', 'authToken', 'householdId'], (items) => {
      sendResponse({
        syncUrl: items.syncUrl || DEFAULT_CONFIG.syncUrl,
        authToken: items.authToken || DEFAULT_CONFIG.authToken,
        householdId: items.householdId || DEFAULT_CONFIG.householdId,
      });
    });
    return true; // Async response
  }

  if (message.action === 'SAVE_CONFIG') {
    const syncUrl = message.syncUrl.trim().replace(/\/+$/, '');
    const finalSyncUrl = syncUrl.endsWith('/api/sync') ? syncUrl : `${syncUrl}/api/sync`;
    chrome.storage.sync.set(
      {
        syncUrl: finalSyncUrl,
        authToken: message.authToken.trim(),
        householdId: message.householdId.trim() || 'default-household',
      },
      () => sendResponse({ success: true, syncUrl: finalSyncUrl })
    );
    return true;
  }

  if (message.action === 'DISPATCH_RECIPE') {
    dispatchRecipeSync(message.recipe)
      .then((res) => sendResponse({ success: true, response: res }))
      .catch((err) => sendResponse({ success: false, error: err.message }));
    return true;
  }
});

/** Formats and posts the recipe mutation to the Castiron sync endpoint. */
async function dispatchRecipeSync(recipe) {
  const config = await new Promise((resolve) =>
    chrome.storage.sync.get(['syncUrl', 'authToken', 'householdId'], resolve)
  );

  const syncUrl = config.syncUrl || DEFAULT_CONFIG.syncUrl;
  const token = config.authToken || '';
  const householdId = config.householdId || DEFAULT_CONFIG.householdId;

  const now = Date.now();
  const recipeId = crypto.randomUUID();

  const payload = {
    title: recipe.title.trim(),
    cookbookId: null,
    servings: Number(recipe.servings) || 4,
    prepTimeMinutes: Number(recipe.prepTimeMinutes) || 0,
    cookTimeMinutes: Number(recipe.cookTimeMinutes) || 0,
    ingredientsJson: JSON.stringify(recipe.ingredients || []),
    instructionsJson: JSON.stringify(recipe.instructions || []),
    notes: recipe.notes ? recipe.notes.trim() : null,
    sourceUrl: recipe.sourceUrl ? recipe.sourceUrl.trim() : null,
    rating: 0,
    isFavorite: Boolean(recipe.isFavorite),
    deletedAt: null,
  };

  const mutation = {
    entityType: 'recipe',
    entityId: recipeId,
    payloadJson: JSON.stringify(payload),
    createdAt: now,
    updatedAt: now,
  };

  const headers = {
    'Content-Type': 'application/json',
  };
  if (token) {
    headers['Authorization'] = `Bearer ${token}`;
  }

  const response = await fetch(syncUrl, {
    method: 'POST',
    headers,
    body: JSON.stringify({
      householdId,
      lastSyncAt: 0,
      mutations: [mutation],
    }),
  });

  if (response.status === 401) {
    throw new Error('Authentication required (401). Please update your Auth Token in Extension Settings.');
  }

  if (!response.ok) {
    throw new Error(`Sync failed with status ${response.status}: ${response.statusText}`);
  }

  return await response.json();
}
