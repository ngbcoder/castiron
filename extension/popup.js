/**
 * Castiron Recipe Clipper — Popup Script
 *
 * Controls Settings panel toggle, Dark/Light mode theme toggle, DOM extraction on active tab,
 * interactive preview form, token auto-fetch for easy login, and sync dispatch.
 */

document.addEventListener('DOMContentLoaded', () => {
  // Theme & Panel elements
  const btnThemeToggle = document.getElementById('btn-theme-toggle');
  const btnSettingsToggle = document.getElementById('btn-settings-toggle');
  const panelSettings = document.getElementById('panel-settings');
  const panelClipper = document.getElementById('panel-clipper');

  // Settings elements
  const inputSyncUrl = document.getElementById('input-sync-url');
  const inputAuthToken = document.getElementById('input-auth-token');
  const inputHouseholdId = document.getElementById('input-household-id');
  const btnSaveSettings = document.getElementById('btn-save-settings');
  const btnFetchToken = document.getElementById('btn-fetch-token');
  const settingsStatus = document.getElementById('settings-status');

  // Clipper elements
  const clipperInitial = document.getElementById('clipper-initial');
  const clipperLoading = document.getElementById('clipper-loading');
  const clipperError = document.getElementById('clipper-error');
  const clipperSuccess = document.getElementById('clipper-success');
  const errorMessage = document.getElementById('error-message');
  const btnClipPage = document.getElementById('btn-clip-page');
  const btnRetry = document.getElementById('btn-retry');
  const btnClipAnother = document.getElementById('btn-clip-another');

  // Form preview elements
  const formPreview = document.getElementById('form-preview');
  const prevTitle = document.getElementById('prev-title');
  const prevServings = document.getElementById('prev-servings');
  const prevPrep = document.getElementById('prev-prep');
  const prevCook = document.getElementById('prev-cook');
  const prevIngredients = document.getElementById('prev-ingredients');
  const prevInstructions = document.getElementById('prev-instructions');
  const prevNotes = document.getElementById('prev-notes');
  const prevFavorite = document.getElementById('prev-favorite');

  let currentExtractedRecipe = null;

  // Load config & theme on startup
  chrome.storage.sync.get(['syncUrl', 'authToken', 'householdId', 'theme'], (items) => {
    if (items.syncUrl) inputSyncUrl.value = items.syncUrl;
    if (items.authToken) inputAuthToken.value = items.authToken;
    if (items.householdId) inputHouseholdId.value = items.householdId;

    const theme = items.theme || 'light';
    applyTheme(theme);
  });

  function applyTheme(theme) {
    if (theme === 'dark') {
      document.body.classList.add('dark-mode');
      btnThemeToggle.textContent = '☀️';
    } else {
      document.body.classList.remove('dark-mode');
      btnThemeToggle.textContent = '🌙';
    }
  }

  // Theme Toggle
  btnThemeToggle.addEventListener('click', () => {
    const isDark = document.body.classList.contains('dark-mode');
    const newTheme = isDark ? 'light' : 'dark';
    applyTheme(newTheme);
    chrome.storage.sync.set({ theme: newTheme });
  });

  // Settings Toggle
  btnSettingsToggle.addEventListener('click', () => {
    panelSettings.classList.toggle('hidden');
  });

  // Auto-Fetch Token for Easy Login
  btnFetchToken.addEventListener('click', async () => {
    settingsStatus.textContent = 'Connecting to web app session…';
    settingsStatus.style.color = '#78716C';

    try {
      const syncUrl = inputSyncUrl.value.trim() || 'https://castironapp.vercel.app/api/sync';
      let baseOrigin = 'https://castironapp.vercel.app';
      try {
        const parsed = new URL(syncUrl);
        baseOrigin = parsed.origin;
      } catch (_) {}

      const tokenUrl = `${baseOrigin}/api/auth/token`;
      const res = await fetch(tokenUrl, {
        method: 'GET',
        credentials: 'include',
      });

      if (!res.ok) {
        throw new Error('Not signed in on web app. Please sign in at ' + baseOrigin + '/login first.');
      }

      const data = await res.json();
      if (data && data.token) {
        inputAuthToken.value = data.token;
        settingsStatus.textContent = '🟢 Successfully linked web session!';
        settingsStatus.style.color = '#166534';
      } else {
        throw new Error('Session token not found in web response.');
      }
    } catch (err) {
      settingsStatus.textContent = err.message || 'Could not fetch session token.';
      settingsStatus.style.color = '#991B1B';
    }
  });

  // Save Settings
  btnSaveSettings.addEventListener('click', () => {
    const syncUrl = inputSyncUrl.value.trim();
    const authToken = inputAuthToken.value.trim();
    const householdId = inputHouseholdId.value.trim();

    chrome.runtime.sendMessage(
      { action: 'SAVE_CONFIG', syncUrl, authToken, householdId },
      (res) => {
        if (res && res.success) {
          settingsStatus.textContent = '🟢 Settings saved!';
          settingsStatus.style.color = '#166534';
          setTimeout(() => {
            settingsStatus.textContent = '';
            panelSettings.classList.add('hidden');
          }, 1200);
        } else {
          settingsStatus.textContent = '🔴 Failed to save settings.';
          settingsStatus.style.color = '#991B1B';
        }
      }
    );
  });

  // Trigger Clip from active page
  btnClipPage.addEventListener('click', performPageClip);
  btnRetry.addEventListener('click', performPageClip);

  btnClipAnother.addEventListener('click', () => {
    clipperSuccess.classList.add('hidden');
    clipperInitial.classList.remove('hidden');
  });

  async function performPageClip() {
    clipperInitial.classList.add('hidden');
    clipperError.classList.add('hidden');
    clipperSuccess.classList.add('hidden');
    formPreview.classList.add('hidden');
    clipperLoading.classList.remove('hidden');

    try {
      const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
      if (!tab || !tab.id) {
        throw new Error('Could not access active tab.');
      }

      const results = await chrome.scripting.executeScript({
        target: { tabId: tab.id },
        files: ['content.js'],
      });

      clipperLoading.classList.add('hidden');

      if (!results || !results[0] || !results[0].result) {
        throw new Error('No recipe data or microdata found on this web page.');
      }

      const extracted = results[0].result;
      currentExtractedRecipe = extracted;

      prevTitle.value = extracted.title || 'Clipped Recipe';
      prevServings.value = extracted.servings || 4;
      prevPrep.value = extracted.prepTimeMinutes || 15;
      prevCook.value = extracted.cookTimeMinutes || 30;
      prevIngredients.value = (extracted.ingredients || []).join('\n');
      prevInstructions.value = (extracted.instructions || []).join('\n');
      prevNotes.value = extracted.notes || '';
      prevFavorite.checked = false;

      formPreview.classList.remove('hidden');
    } catch (err) {
      clipperLoading.classList.add('hidden');
      errorMessage.textContent = err.message || 'Failed to clip recipe from page.';
      clipperError.classList.remove('hidden');
    }
  }

  formPreview.addEventListener('submit', (e) => {
    e.preventDefault();

    const recipe = {
      title: prevTitle.value.trim(),
      servings: Number(prevServings.value) || 4,
      prepTimeMinutes: Number(prevPrep.value) || 0,
      cookTimeMinutes: Number(prevCook.value) || 0,
      ingredients: prevIngredients.value
        .split('\n')
        .map((s) => s.trim())
        .filter(Boolean),
      instructions: prevInstructions.value
        .split('\n')
        .map((s) => s.trim())
        .filter(Boolean),
      notes: prevNotes.value.trim(),
      sourceUrl: currentExtractedRecipe?.sourceUrl || '',
      isFavorite: prevFavorite.checked,
    };

    formPreview.classList.add('hidden');
    clipperLoading.classList.remove('hidden');

    chrome.runtime.sendMessage({ action: 'DISPATCH_RECIPE', recipe }, (res) => {
      clipperLoading.classList.add('hidden');
      if (res && res.success) {
        clipperSuccess.classList.remove('hidden');
      } else {
        errorMessage.textContent = res?.error || 'Failed to sync recipe with Castiron.';
        clipperError.classList.remove('hidden');
        formPreview.classList.remove('hidden');
      }
    });
  });
});
