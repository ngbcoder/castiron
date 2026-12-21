/**
 * Castiron Recipe Clipper — DOM Content Extractor Script
 *
 * Extracts Schema.org/Recipe JSON-LD graphs, Microdata, and OpenGraph
 * fallbacks directly from the active web page DOM.
 */

(function () {
  /** Parses ISO 8601 duration strings (e.g. PT1H30M, PT15M, P0DT0H45M) into minutes. */
  function parseIsoDuration(duration) {
    if (!duration || typeof duration !== 'string') return 0;
    const match = duration.match(
      /P(?:(\d+)D)?T?(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?/i
    );
    if (!match) return 0;
    const days = parseInt(match[1] || '0', 10);
    const hours = parseInt(match[2] || '0', 10);
    const minutes = parseInt(match[3] || '0', 10);
    return days * 1440 + hours * 60 + minutes;
  }

  /** Cleans HTML tags and entities from string. */
  function cleanText(raw) {
    if (!raw || typeof raw !== 'string') return '';
    return raw
      .replace(/<[^>]*>/g, '')
      .replace(/&nbsp;/g, ' ')
      .replace(/&amp;/g, '&')
      .replace(/&lt;/g, '<')
      .replace(/&gt;/g, '>')
      .replace(/&#39;/g, "'")
      .replace(/&quot;/g, '"')
      .trim();
  }

  /** Extracts number of servings from recipeYield string or array. */
  function parseServings(recipeYield) {
    if (!recipeYield) return 4;
    const raw = Array.isArray(recipeYield) ? recipeYield.join(' ') : String(recipeYield);
    const match = raw.match(/(\d+)/);
    return match ? parseInt(match[1], 10) : 4;
  }

  /** Recursively flattens recipeInstructions (HowToStep / HowToSection / strings). */
  function flattenInstructions(instructions) {
    const result = [];
    if (!instructions) return result;

    const items = Array.isArray(instructions) ? instructions : [instructions];

    for (const item of items) {
      if (typeof item === 'string') {
        const cleaned = cleanText(item);
        if (cleaned) result.push(cleaned);
      } else if (item && typeof item === 'object') {
        const type = String(item['@type'] || '');
        if (type.includes('HowToSection') || item.itemListElement) {
          const sectionName = cleanText(item.name || item.title || '');
          if (sectionName) {
            result.push(`## ${sectionName}`);
          }
          if (Array.isArray(item.itemListElement)) {
            result.push(...flattenInstructions(item.itemListElement));
          }
        } else if (type.includes('HowToStep') || item.text) {
          const text = cleanText(item.text || item.description || item.name || '');
          if (text) result.push(text);
        }
      }
    }
    return result;
  }

  /** Resolves image URL from Schema.org image field. */
  function extractImage(image) {
    if (!image) return null;
    if (typeof image === 'string') return image;
    if (Array.isArray(image) && image.length > 0) {
      return extractImage(image[0]);
    }
    if (typeof image === 'object' && image.url) {
      return image.url;
    }
    return null;
  }

  /** Scans JSON-LD scripts for Schema.org/Recipe. */
  function extractJsonLd() {
    const scripts = document.querySelectorAll('script[type="application/ld+json"]');
    for (const script of scripts) {
      try {
        const content = script.textContent.trim();
        if (!content) continue;
        const parsed = JSON.parse(content);
        const candidates = [];

        function checkNode(node) {
          if (!node || typeof node !== 'object') return;
          if (Array.isArray(node)) {
            node.forEach(checkNode);
            return;
          }
          if (node['@graph'] && Array.isArray(node['@graph'])) {
            node['@graph'].forEach(checkNode);
            return;
          }
          const type = node['@type'];
          const isRecipe =
            (typeof type === 'string' && type.toLowerCase() === 'recipe') ||
            (Array.isArray(type) && type.some((t) => String(t).toLowerCase() === 'recipe'));

          if (isRecipe) {
            candidates.push(node);
          }
        }

        checkNode(parsed);

        if (candidates.length > 0) {
          const recipeNode = candidates[0];
          const rawIng = recipeNode.recipeIngredient || recipeNode.ingredients || [];
          const ingredients = (Array.isArray(rawIng) ? rawIng : [rawIng])
            .map(cleanText)
            .filter(Boolean);

          const instructions = flattenInstructions(recipeNode.recipeInstructions);

          return {
            title: cleanText(recipeNode.name || document.title),
            servings: parseServings(recipeNode.recipeYield),
            prepTimeMinutes: parseIsoDuration(recipeNode.prepTime),
            cookTimeMinutes: parseIsoDuration(recipeNode.cookTime || recipeNode.totalTime),
            ingredients,
            instructions,
            notes: cleanText(recipeNode.description || ''),
            sourceUrl: window.location.href,
            imageUrl: extractImage(recipeNode.image),
          };
        }
      } catch (e) {
        // Skip malformed JSON-LD script blocks
      }
    }
    return null;
  }

  /** Fallback DOM Microdata & OpenGraph parser. */
  function extractDomFallback() {
    const titleEl =
      document.querySelector('meta[property="og:title"]') ||
      document.querySelector('h1') ||
      document.title;
    const title = cleanText(
      typeof titleEl === 'string'
        ? titleEl
        : titleEl?.getAttribute('content') || titleEl?.textContent || document.title
    );

    const descEl =
      document.querySelector('meta[property="og:description"]') ||
      document.querySelector('meta[name="description"]');
    const notes = cleanText(descEl?.getAttribute('content') || '');

    const imgEl = document.querySelector('meta[property="og:image"]');
    const imageUrl = imgEl?.getAttribute('content') || null;

    // Collect DOM list elements matching common recipe selectors
    const ingredients = [];
    const ingEls = document.querySelectorAll(
      '[class*="ingredient"], [id*="ingredient"], ul.ingredients li, .recipe-ingredients li'
    );
    ingEls.forEach((el) => {
      const text = cleanText(el.textContent);
      if (text && text.length > 2 && text.length < 200 && !ingredients.includes(text)) {
        ingredients.push(text);
      }
    });

    const instructions = [];
    const instEls = document.querySelectorAll(
      '[class*="instruction"], [class*="step"], [id*="instruction"], ol.instructions li, .recipe-steps li'
    );
    instEls.forEach((el) => {
      const text = cleanText(el.textContent);
      if (text && text.length > 5 && !instructions.includes(text)) {
        instructions.push(text);
      }
    });

    return {
      title: title || 'Clipped Web Recipe',
      servings: 4,
      prepTimeMinutes: 15,
      cookTimeMinutes: 30,
      ingredients,
      instructions,
      notes,
      sourceUrl: window.location.href,
      imageUrl,
    };
  }

  // Execute extraction
  const jsonLdRecipe = extractJsonLd();
  if (jsonLdRecipe && jsonLdRecipe.ingredients.length > 0) {
    return jsonLdRecipe;
  }

  return extractDomFallback();
})();
