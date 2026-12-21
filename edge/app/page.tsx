'use client';

import { useEffect, useState } from 'react';
import Link from 'next/link';
import { fetchSyncData, type Recipe, type GroceryItem, type PantryItem } from '@/lib/sync';

export default function DashboardPage() {
  const [recipes, setRecipes] = useState<Recipe[]>([]);
  const [groceries, setGroceries] = useState<GroceryItem[]>([]);
  const [pantry, setPantry] = useState<PantryItem[]>([]);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    async function loadData() {
      try {
        const data = await fetchSyncData();
        if (data) {
          if (Array.isArray(data.recipes)) {
            setRecipes(data.recipes.filter((r) => !r.deletedAt));
          }
          if (Array.isArray(data.groceries)) {
            setGroceries(data.groceries.filter((g) => !g.deletedAt));
          }
          if (Array.isArray(data.pantryItems)) {
            setPantry(data.pantryItems.filter((p) => !p.deletedAt));
          }
        }
      } catch (_) {
      } finally {
        setLoading(false);
      }
    }
    loadData();
  }, []);

  const favoriteRecipes = recipes.filter((r) => r.isFavorite);
  const uncheckedGroceries = groceries.filter((g) => !g.isChecked);

  return (
    <div className="max-w-6xl mx-auto py-8 space-y-8">
      {/* Welcome Banner */}
      <div className="bg-white rounded-3xl border border-[#E8E2D9] p-8 shadow-sm flex flex-col md:flex-row items-start md:items-center justify-between gap-6">
        <div>
          <span className="text-xs font-semibold uppercase tracking-wider text-[#C85A32] bg-[#FAF7F2] px-3 py-1 rounded-full border border-[#E8E2D9]">
            Castiron Web Kitchen
          </span>
          <h1 className="text-3xl font-serif font-bold text-[#1E1B18] mt-3 mb-2">
            Welcome to Your Family Kitchen
          </h1>
          <p className="text-sm text-[#78716C] max-w-xl">
            Manage your recipes, organize smart grocery lists, and track pantry inventory in real-time across mobile and web.
          </p>
        </div>

        <div className="flex flex-wrap gap-3">
          <Link
            href="/recipes/new"
            className="px-5 py-2.5 rounded-full bg-[#C85A32] text-white font-medium hover:bg-[#b04d27] transition-colors shadow-sm text-sm"
          >
            + Add Recipe
          </Link>
          <Link
            href="/grocery"
            className="px-5 py-2.5 rounded-full border border-[#E8E2D9] hover:bg-[#FAF7F2] text-sm font-medium transition-colors"
          >
            View Grocery List
          </Link>
        </div>
      </div>

      {/* Stats Cards */}
      <div className="grid grid-cols-1 sm:grid-cols-3 gap-6">
        <Link
          href="/recipes"
          className="bg-white rounded-3xl border border-[#E8E2D9] p-6 hover:shadow-md transition-all flex items-center justify-between group"
        >
          <div>
            <div className="text-xs uppercase font-semibold text-[#78716C] mb-1">Recipe Box</div>
            <div className="text-3xl font-serif font-bold text-[#1E1B18]">
              {loading ? '…' : recipes.length}
            </div>
          </div>
          <div className="w-12 h-12 rounded-2xl bg-[#FAF7F2] flex items-center justify-center text-[#C85A32] group-hover:bg-[#C85A32] group-hover:text-white transition-colors">
            📖
          </div>
        </Link>

        <Link
          href="/grocery"
          className="bg-white rounded-3xl border border-[#E8E2D9] p-6 hover:shadow-md transition-all flex items-center justify-between group"
        >
          <div>
            <div className="text-xs uppercase font-semibold text-[#78716C] mb-1">Grocery Items</div>
            <div className="text-3xl font-serif font-bold text-[#1E1B18]">
              {loading ? '…' : uncheckedGroceries.length}
            </div>
          </div>
          <div className="w-12 h-12 rounded-2xl bg-[#FAF7F2] flex items-center justify-center text-[#C85A32] group-hover:bg-[#C85A32] group-hover:text-white transition-colors">
            🛒
          </div>
        </Link>

        <Link
          href="/pantry"
          className="bg-white rounded-3xl border border-[#E8E2D9] p-6 hover:shadow-md transition-all flex items-center justify-between group"
        >
          <div>
            <div className="text-xs uppercase font-semibold text-[#78716C] mb-1">Pantry Stock</div>
            <div className="text-3xl font-serif font-bold text-[#1E1B18]">
              {loading ? '…' : pantry.length}
            </div>
          </div>
          <div className="w-12 h-12 rounded-2xl bg-[#FAF7F2] flex items-center justify-center text-[#C85A32] group-hover:bg-[#C85A32] group-hover:text-white transition-colors">
            🥫
          </div>
        </Link>
      </div>

      {/* Favorite Recipes Preview */}
      <div className="space-y-4">
        <div className="flex items-center justify-between">
          <h2 className="text-xl font-serif font-bold text-[#1E1B18]">
            Favorite Family Recipes
          </h2>
          <Link
            href="/recipes"
            className="text-sm font-medium text-[#C85A32] hover:underline"
          >
            View all →
          </Link>
        </div>

        {loading && (
          <div className="text-center py-12 text-[#78716C] animate-pulse">
            Loading recipes...
          </div>
        )}

        {!loading && favoriteRecipes.length === 0 && (
          <div className="bg-white rounded-3xl border border-[#E8E2D9] p-8 text-center">
            <p className="text-sm text-[#78716C] mb-3">No favorite recipes marked yet.</p>
            <Link
              href="/recipes"
              className="inline-block px-4 py-2 rounded-full bg-[#C85A32] text-white text-sm font-medium"
            >
              Browse Recipe Box
            </Link>
          </div>
        )}

        <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-6">
          {favoriteRecipes.slice(0, 3).map((recipe) => (
            <Link
              key={recipe.id}
              href={`/recipes/${recipe.id}`}
              className="group bg-white rounded-3xl border border-[#E8E2D9] p-6 hover:shadow-md transition-all flex flex-col justify-between"
            >
              <div>
                <div className="flex items-start justify-between gap-2 mb-3">
                  <h3 className="font-serif font-bold text-lg group-hover:text-[#C85A32] transition-colors line-clamp-1">
                    {recipe.title}
                  </h3>
                  <span className="text-red-500 font-bold text-sm">♥</span>
                </div>
                <p className="text-xs text-[#78716C] line-clamp-2 mb-4">
                  {recipe.notes || 'No description notes provided.'}
                </p>
              </div>

              <div className="flex items-center justify-between text-xs text-[#78716C] pt-4 border-t border-[#F2EDE4]">
                <span>⏱ {recipe.prepTimeMinutes + recipe.cookTimeMinutes} mins</span>
                <span>🍽 {recipe.servings} servings</span>
              </div>
            </Link>
          ))}
        </div>
      </div>
    </div>
  );
}
