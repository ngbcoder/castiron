/**
 * Client for the Castiron sync API (`POST /api/sync`) — the plain
 * serverless functions in `edge/api/`, deployed on the same Vercel
 * project/domain as this Next.js app (`castironapp.vercel.app`), so
 * calls are same-origin. Verified with the short-lived (15 min) Neon
 * Auth JWT. Recipes are exchanged as sync mutations carrying the
 * mobile payload shape (`ingredientsJson`/`instructionsJson` strings,
 * `updatedAt` epoch ms, `deletedAt` tombstone).
 */

export interface Recipe {
  id: string;
  householdId: string;
  title: string;
  cookbookId?: string | null;
  photoPath?: string | null;
  servings: number;
  prepTimeMinutes: number;
  cookTimeMinutes: number;
  ingredientsJson: string;
  instructionsJson: string;
  notes?: string | null;
  sourceUrl?: string | null;
  rating: number;
  isFavorite: boolean;
  updatedAt: number;
  deletedAt?: number | null;
}

export interface SyncResponse {
  serverTime: number;
  recipes: Recipe[];
  groceries?: GroceryItem[];
  pantryItems?: PantryItem[];
  acknowledgedMutations: number[];
  [key: string]: unknown;
}

export interface GroceryItem {
  id: string;
  householdId: string;
  recipeId?: string | null;
  name: string;
  quantity: number;
  unit: string;
  aisle: string;
  isChecked: boolean;
  sortOrder: number;
  updatedAt: number;
  deletedAt?: number | null;
}

export interface PantryItem {
  id: string;
  householdId: string;
  name: string;
  quantity: number;
  unit: string;
  storageZone: string;
  expirationDate?: string | null;
  barcode?: string | null;
  updatedAt: number;
  deletedAt?: number | null;
}

/**
 * Mobile's pre-household local id. The edge claims a memberless
 * household for its first authenticated caller, so a web user signed in
 * with the same Neon account syncs the same household the mobile app
 * uses until a server-issued household is joined. Override with
 * `NEXT_PUBLIC_HOUSEHOLD_ID` when a specific household is intended.
 */
export const DEFAULT_HOUSEHOLD_ID =
  process.env.NEXT_PUBLIC_HOUSEHOLD_ID || 'default-household';

// Same-origin by default (single Vercel deployment). Override only
// for local web dev against a deployed API.
const SYNC_URL = process.env.NEXT_PUBLIC_SYNC_URL || '/api/sync';

/**
 * Session JWT for the sync API, exchanged from the Neon Auth session
 * cookie via the same-origin `/api/auth/token` proxy (Better Auth JWT
 * plugin, EdDSA, ~15 min). Cached in memory until shortly before `exp`,
 * mirroring the mobile `AuthService.getAccessToken` behaviour.
 */
let cachedToken: { token: string; expiresAt: number } | null = null;

function tokenExpiry(token: string): number | null {
  try {
    const payload = token.split('.')[1];
    if (!payload) return null;
    const base64 = payload.replace(/-/g, '+').replace(/_/g, '/');
    const padded = base64.padEnd(Math.ceil(base64.length / 4) * 4, '=');
    const claims = JSON.parse(atob(padded)) as { exp?: number };
    return typeof claims.exp === 'number' ? claims.exp * 1000 : null;
  } catch {
    return null;
  }
}

export async function getAccessToken(): Promise<string> {
  if (
    cachedToken &&
    cachedToken.expiresAt > Date.now() + 30_000
  ) {
    return cachedToken.token;
  }
  const res = await fetch('/api/auth/token');
  if (!res.ok) {
    throw new Error('Could not get an access token. Please sign in again.');
  }
  const body = (await res.json()) as { token?: string };
  if (!body.token) {
    throw new Error('Could not get an access token. Please sign in again.');
  }
  cachedToken = {
    token: body.token,
    // Unparseable expiry: treat as already expired (refetch next time).
    expiresAt: tokenExpiry(body.token) ?? 0,
  };
  return body.token;
}

export function clearAccessTokenCache() {
  cachedToken = null;
}

export interface SyncMutation {
  entityType: 'recipe' | 'grocery' | 'pantry' | 'mealPlan';
  entityId: string;
  /** Mobile payload: stringified recipe fields incl. `updatedAt`. */
  payloadJson: string;
  createdAt: number;
  /** Top-level `updatedAt` the edge uses for last-write-wins. */
  updatedAt: number;
}

async function postSync(
  mutations: SyncMutation[],
  householdId: string = DEFAULT_HOUSEHOLD_ID,
): Promise<SyncResponse> {
  const token = await getAccessToken();
  const res = await fetch(SYNC_URL, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${token}`,
    },
    body: JSON.stringify({
      householdId,
      lastSyncAt: 0,
      mutations,
    }),
  });
  if (res.status === 401) {
    clearAccessTokenCache();
    throw new Error('Session expired. Please sign in again.');
  }
  if (!res.ok) {
    throw new Error(`Sync failed: ${res.status} ${res.statusText}`);
  }
  return (await res.json()) as SyncResponse;
}

/** Full recipe delta (`lastSyncAt: 0`) for the household. */
export async function fetchSyncData(
  householdId: string = DEFAULT_HOUSEHOLD_ID,
): Promise<SyncResponse> {
  return postSync([], householdId);
}

/** Pushes a single mutation and returns the sync response. */
export async function pushSyncMutation(
  mutation: SyncMutation,
  householdId: string = DEFAULT_HOUSEHOLD_ID,
): Promise<SyncResponse> {
  return postSync([mutation], householdId);
}

/**
 * Mobile-shaped recipe payload for create/edit mutations. `photoPath`
 * is a device-local path and is never synced (the edge schema has no
 * column for it), matching `RecipeEditService._enqueue`.
 */
export function recipeMutationPayload(recipe: Recipe): string {
  return JSON.stringify({
    title: recipe.title,
    cookbookId: recipe.cookbookId ?? null,
    servings: recipe.servings,
    prepTimeMinutes: recipe.prepTimeMinutes,
    cookTimeMinutes: recipe.cookTimeMinutes,
    ingredientsJson: recipe.ingredientsJson,
    instructionsJson: recipe.instructionsJson,
    notes: recipe.notes ?? null,
    sourceUrl: recipe.sourceUrl ?? null,
    rating: recipe.rating,
    isFavorite: recipe.isFavorite,
    deletedAt: recipe.deletedAt ?? null,
  });
}

export interface RecipeFormValues {
  title: string;
  servings: number;
  prepTimeMinutes: number;
  cookTimeMinutes: number;
  ingredients: string[];
  instructions: string[];
  notes: string | null;
  sourceUrl: string | null;
  rating: number;
  isFavorite: boolean;
}

/** Builds the stored recipe record from form values (create/edit). */
export function recipeFromFormValues(
  id: string,
  values: RecipeFormValues,
  now: number,
  base?: Recipe,
): Recipe {
  return {
    id,
    householdId: base?.householdId ?? DEFAULT_HOUSEHOLD_ID,
    title: values.title,
    cookbookId: base?.cookbookId ?? null,
    photoPath: base?.photoPath ?? null,
    servings: values.servings,
    prepTimeMinutes: values.prepTimeMinutes,
    cookTimeMinutes: values.cookTimeMinutes,
    ingredientsJson: JSON.stringify(values.ingredients),
    instructionsJson: JSON.stringify(values.instructions),
    notes: values.notes,
    sourceUrl: values.sourceUrl,
    rating: values.rating,
    isFavorite: values.isFavorite,
    updatedAt: now,
    deletedAt: null,
  };
}

export function recipeMutation(recipe: Recipe, now: number): SyncMutation {
  return {
    entityType: 'recipe',
    entityId: recipe.id,
    payloadJson: recipeMutationPayload(recipe),
    createdAt: now,
    updatedAt: recipe.updatedAt,
  };
}

export function groceryMutationPayload(item: GroceryItem): string {
  return JSON.stringify({
    recipeId: item.recipeId ?? null,
    name: item.name,
    quantity: item.quantity,
    unit: item.unit,
    aisle: item.aisle,
    isChecked: item.isChecked,
    sortOrder: item.sortOrder,
    deletedAt: item.deletedAt ?? null,
  });
}

export function pantryMutationPayload(item: PantryItem): string {
  return JSON.stringify({
    name: item.name,
    quantity: item.quantity,
    unit: item.unit,
    storageZone: item.storageZone,
    expirationDate: item.expirationDate ?? null,
    barcode: item.barcode ?? null,
    deletedAt: item.deletedAt ?? null,
  });
}

export function groceryMutation(item: GroceryItem, now: number): SyncMutation {
  return {
    entityType: 'grocery',
    entityId: item.id,
    payloadJson: groceryMutationPayload(item),
    createdAt: now,
    updatedAt: item.updatedAt,
  };
}

export function pantryMutation(item: PantryItem, now: number): SyncMutation {
  return {
    entityType: 'pantry',
    entityId: item.id,
    payloadJson: pantryMutationPayload(item),
    createdAt: now,
    updatedAt: item.updatedAt,
  };
}
