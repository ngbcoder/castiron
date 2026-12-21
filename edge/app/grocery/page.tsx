'use client';

import { useEffect, useState } from 'react';
import Link from 'next/link';
import {
  fetchSyncData,
  pushSyncMutation,
  groceryMutation,
  type GroceryItem,
} from '@/lib/sync';

export default function GroceryPage() {
  const [items, setItems] = useState<GroceryItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const [newName, setNewName] = useState('');
  const [newQuantity, setNewQuantity] = useState('1');
  const [newUnit, setNewUnit] = useState('');
  const [newAisle, setNewAisle] = useState('Produce');

  const aisles = ['Produce', 'Dairy', 'Baking', 'Meat', 'Canned Goods', 'Other'];

  async function loadGroceries() {
    try {
      const data = await fetchSyncData();
      if (data && Array.isArray(data.groceries)) {
        const active = data.groceries.filter((g: GroceryItem) => !g.deletedAt);
        setItems(active);
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Failed to load grocery list');
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    loadGroceries();
  }, []);

  async function handleToggleCheck(item: GroceryItem) {
    const now = Date.now();
    const updated: GroceryItem = {
      ...item,
      isChecked: !item.isChecked,
      updatedAt: now,
    };
    setItems((prev) => prev.map((g) => (g.id === item.id ? updated : g)));
    try {
      await pushSyncMutation(groceryMutation(updated, now));
    } catch (err) {
      setError('Failed to update item state');
      loadGroceries();
    }
  }

  async function handleDelete(item: GroceryItem) {
    const now = Date.now();
    const tombstone: GroceryItem = {
      ...item,
      deletedAt: now,
      updatedAt: now,
    };
    setItems((prev) => prev.filter((g) => g.id !== item.id));
    try {
      await pushSyncMutation(groceryMutation(tombstone, now));
    } catch (err) {
      setError('Failed to delete item');
      loadGroceries();
    }
  }

  async function handleAddItem(e: React.FormEvent) {
    e.preventDefault();
    if (!newName.trim()) return;

    const now = Date.now();
    const newItem: GroceryItem = {
      id: crypto.randomUUID(),
      householdId: items[0]?.householdId ?? 'default-household',
      name: newName.trim(),
      quantity: parseFloat(newQuantity) || 1,
      unit: newUnit.trim(),
      aisle: newAisle,
      isChecked: false,
      sortOrder: items.length,
      updatedAt: now,
      deletedAt: null,
    };

    setItems((prev) => [newItem, ...prev]);
    setNewName('');
    setNewQuantity('1');
    setNewUnit('');

    try {
      await pushSyncMutation(groceryMutation(newItem, now));
    } catch (err) {
      setError('Failed to add grocery item');
      loadGroceries();
    }
  }

  // Group by aisle
  const grouped: Record<string, GroceryItem[]> = {};
  for (const aisle of aisles) {
    grouped[aisle] = items.filter((i) => i.aisle === aisle);
  }
  // Any items in other aisles
  const otherItems = items.filter((i) => !aisles.includes(i.aisle));
  if (otherItems.length > 0) {
    grouped['Other'] = [...(grouped['Other'] || []), ...otherItems];
  }

  return (
    <div className="max-w-4xl mx-auto py-6 space-y-8">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
        <div>
          <h1 className="text-3xl font-serif font-bold text-[#1E1B18]">
            Smart Grocery List
          </h1>
          <p className="text-sm text-[#78716C]">
            Live multi-shopper grocery sync across devices
          </p>
        </div>
      </div>

      {/* Add Item Form */}
      <form onSubmit={handleAddItem} className="bg-white rounded-3xl border border-[#E8E2D9] p-6 shadow-sm grid grid-cols-1 sm:grid-cols-5 gap-4 items-end">
        <div className="sm:col-span-2">
          <label className="block text-xs font-semibold text-[#78716C] mb-1 uppercase tracking-wider">
            Item Name
          </label>
          <input
            type="text"
            required
            value={newName}
            onChange={(e) => setNewName(e.target.value)}
            placeholder="e.g. Organic Almond Milk"
            className="w-full px-4 py-2.5 rounded-xl border border-[#E8E2D9] focus:outline-none focus:ring-2 focus:ring-[#C85A32] bg-[#FAF7F2] text-sm"
          />
        </div>
        <div>
          <label className="block text-xs font-semibold text-[#78716C] mb-1 uppercase tracking-wider">
            Quantity & Unit
          </label>
          <div className="flex gap-2">
            <input
              type="number"
              step="any"
              min="0"
              value={newQuantity}
              onChange={(e) => setNewQuantity(e.target.value)}
              className="w-16 px-2 py-2.5 rounded-xl border border-[#E8E2D9] bg-[#FAF7F2] text-sm"
            />
            <input
              type="text"
              value={newUnit}
              onChange={(e) => setNewUnit(e.target.value)}
              placeholder="gal / lbs"
              className="w-full px-3 py-2.5 rounded-xl border border-[#E8E2D9] bg-[#FAF7F2] text-sm"
            />
          </div>
        </div>
        <div>
          <label className="block text-xs font-semibold text-[#78716C] mb-1 uppercase tracking-wider">
            Aisle
          </label>
          <select
            value={newAisle}
            onChange={(e) => setNewAisle(e.target.value)}
            className="w-full px-3 py-2.5 rounded-xl border border-[#E8E2D9] bg-[#FAF7F2] text-sm"
          >
            {aisles.map((a) => (
              <option key={a} value={a}>
                {a}
              </option>
            ))}
          </select>
        </div>
        <button
          type="submit"
          className="py-2.5 px-4 rounded-xl bg-[#C85A32] text-white font-semibold hover:bg-[#b04d27] transition-colors text-sm shadow-sm cursor-pointer"
        >
          + Add Item
        </button>
      </form>

      {loading && (
        <div className="text-center py-12 text-[#78716C] animate-pulse">
          Loading grocery list...
        </div>
      )}

      {error && (
        <div className="p-4 rounded-2xl bg-amber-50 text-amber-800 border border-amber-200 text-sm">
          {error}
        </div>
      )}

      {!loading && items.length === 0 && (
        <div className="text-center py-16 bg-white rounded-3xl border border-[#E8E2D9] p-8">
          <h3 className="text-lg font-serif font-bold text-[#1E1B18] mb-1">
            Your grocery list is empty
          </h3>
          <p className="text-sm text-[#78716C]">
            Add items above or compile from meal plans and recipes.
          </p>
        </div>
      )}

      {/* Grocery Sections by Aisle */}
      <div className="space-y-6">
        {aisles.map((aisle) => {
          const aisleItems = grouped[aisle] || [];
          if (aisleItems.length === 0) return null;

          return (
            <div key={aisle} className="bg-white rounded-3xl border border-[#E8E2D9] p-6 shadow-sm">
              <h2 className="font-serif font-bold text-lg text-[#1E1B18] mb-4 flex items-center justify-between">
                <span>{aisle}</span>
                <span className="text-xs font-sans font-normal text-[#78716C] bg-[#FAF7F2] px-2.5 py-1 rounded-full">
                  {aisleItems.filter((i) => i.isChecked).length} / {aisleItems.length} checked
                </span>
              </h2>

              <ul className="space-y-3">
                {aisleItems.map((item) => (
                  <li
                    key={item.id}
                    className="flex items-center justify-between p-3 rounded-2xl bg-[#FAF7F2]/60 hover:bg-[#FAF7F2] transition-colors"
                  >
                    <label className="flex items-center gap-3 cursor-pointer flex-1">
                      <input
                        type="checkbox"
                        checked={item.isChecked}
                        onChange={() => handleToggleCheck(item)}
                        className="w-4 h-4 text-[#C85A32] rounded focus:ring-[#C85A32]"
                      />
                      <span
                        className={`text-sm font-medium ${
                          item.isChecked ? 'line-through text-[#78716C]' : 'text-[#1E1B18]'
                        }`}
                      >
                        {item.name}
                        {item.quantity > 0 && (
                          <span className="text-xs text-[#78716C] ml-2">
                            ({item.quantity} {item.unit})
                          </span>
                        )}
                      </span>
                    </label>

                    <button
                      type="button"
                      onClick={() => handleDelete(item)}
                      className="text-xs text-red-600 hover:text-red-800 px-2 py-1 rounded cursor-pointer"
                    >
                      Delete
                    </button>
                  </li>
                ))}
              </ul>
            </div>
          );
        })}
      </div>
    </div>
  );
}
