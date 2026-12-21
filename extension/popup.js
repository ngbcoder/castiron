/**
 * Castiron Recipe Clipper — Popup Script
 *
 * Controls Settings panel toggle, triggers DOM extraction on active tab,
 * renders interactive preview form, and posts recipe sync via background worker.
 */

document.addEventListener('DOMContentLoaded', () => {
  // Panel elements
  const btnSettingsToggle = document.getElementById('btn-settings-toggle');
  const panelSettings = document.getElementById('panel-settings');
  const panelClipper = document.getElementById('panel-clipper');

  // Settings elements
  const inputSyncUrl = document.getElementById('input-sync-url');
  const inputAuthToken = document.getElementById('input-auth-token');
  const inputHouseholdId = document.getElementById('input-household-id');
  const btnSaveSettings = document.getElementById('btn-save-settings');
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

  // Load config on startup
  chrome.runtime.sendMessage({ action: 'GET_CONFIG' }, (config) => {
    if (config) {
      inputSyncUrl.value = config.syncUrl || 'https://castironapp.vercel.app/api/sync';
      inputAuthToken.value = config.authToken || '';
      inputHouseholdId.value = config.householdId || 'default-household';
    }
  });

  // Settings Toggle
  btnSettingsToggle.addEventListener('click', () => {
    panelSettings.classList.toggle('hidden');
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

      // Execute content.js extraction script on active tab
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

      // Populate preview form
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

  // Handle preview form submission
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
