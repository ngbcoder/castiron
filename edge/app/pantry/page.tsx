'use client';

import { useEffect, useState } from 'react';
import Link from 'next/link';
import {
  fetchSyncData,
  pushSyncMutation,
  pantryMutation,
  type PantryItem,
} from '@/lib/sync';

export default function PantryPage() {
  const [items, setItems] = useState<PantryItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const [newName, setNewName] = useState('');
  const [newQuantity, setNewQuantity] = useState('1');
  const [newUnit, setNewUnit] = useState('items');
  const [newZone, setNewZone] = useState('cupboard');
  const [newExpiration, setNewExpiration] = useState('');

  const zones = [
    { key: 'fridge', label: 'Refrigerator' },
    { key: 'freezer', label: 'Freezer' },
    { key: 'cupboard', label: 'Cupboard' },
    { key: 'spice', label: 'Spice Rack' },
  ];

  async function loadPantry() {
    try {
      const data = await fetchSyncData();
      if (data && Array.isArray(data.pantryItems)) {
        const active = data.pantryItems.filter((p: PantryItem) => !p.deletedAt);
        setItems(active);
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Failed to load pantry inventory');
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    loadPantry();
  }, []);

  async function handleDelete(item: PantryItem) {
    const now = Date.now();
    const tombstone: PantryItem = {
      ...item,
      deletedAt: now,
      updatedAt: now,
    };
    setItems((prev) => prev.filter((p) => p.id !== item.id));
    try {
      await pushSyncMutation(pantryMutation(tombstone, now));
    } catch (err) {
      setError('Failed to delete pantry item');
      loadPantry();
    }
  }

  async function handleAddItem(e: React.FormEvent) {
    e.preventDefault();
    if (!newName.trim()) return;

    const now = Date.now();
    const newItem: PantryItem = {
      id: crypto.randomUUID(),
      householdId: items[0]?.householdId ?? 'default-household',
      name: newName.trim(),
      quantity: parseFloat(newQuantity) || 1,
      unit: newUnit.trim(),
      storageZone: newZone,
      expirationDate: newExpiration ? newExpiration : null,
      barcode: null,
      updatedAt: now,
      deletedAt: null,
    };

    setItems((prev) => [newItem, ...prev]);
    setNewName('');
    setNewQuantity('1');
    setNewUnit('items');
    setNewExpiration('');

    try {
      await pushSyncMutation(pantryMutation(newItem, now));
    } catch (err) {
      setError('Failed to add pantry item');
      loadPantry();
    }
  }

  // Group by zone
  const grouped: Record<string, PantryItem[]> = {};
  for (const z of zones) {
    grouped[z.key] = items.filter((i) => i.storageZone === z.key);
  }

  return (
    <div className="max-w-4xl mx-auto py-6 space-y-8">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
        <div>
          <h1 className="text-3xl font-serif font-bold text-[#1E1B18]">
            Pantry Inventory
          </h1>
          <p className="text-sm text-[#78716C]">
            Multi-zone ingredient tracking & freshness monitoring
          </p>
        </div>
      </div>

      {/* Add Item Form */}
      <form onSubmit={handleAddItem} className="bg-white rounded-3xl border border-[#E8E2D9] p-6 shadow-sm grid grid-cols-1 sm:grid-cols-6 gap-4 items-end">
        <div className="sm:col-span-2">
          <label className="block text-xs font-semibold text-[#78716C] mb-1 uppercase tracking-wider">
            Ingredient Name
          </label>
          <input
            type="text"
            required
            value={newName}
            onChange={(e) => setNewName(e.target.value)}
            placeholder="e.g. Extra Virgin Olive Oil"
            className="w-full px-4 py-2.5 rounded-xl border border-[#E8E2D9] focus:outline-none focus:ring-2 focus:ring-[#C85A32] bg-[#FAF7F2] text-sm"
          />
        </div>
        <div>
          <label className="block text-xs font-semibold text-[#78716C] mb-1 uppercase tracking-wider">
            Quantity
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
              placeholder="bottles"
              className="w-full px-3 py-2.5 rounded-xl border border-[#E8E2D9] bg-[#FAF7F2] text-sm"
            />
          </div>
        </div>
        <div>
          <label className="block text-xs font-semibold text-[#78716C] mb-1 uppercase tracking-wider">
            Storage Zone
          </label>
          <select
            value={newZone}
            onChange={(e) => setNewZone(e.target.value)}
            className="w-full px-3 py-2.5 rounded-xl border border-[#E8E2D9] bg-[#FAF7F2] text-sm"
          >
            {zones.map((z) => (
              <option key={z.key} value={z.key}>
                {z.label}
              </option>
            ))}
          </select>
        </div>
        <div>
          <label className="block text-xs font-semibold text-[#78716C] mb-1 uppercase tracking-wider">
            Expires
          </label>
          <input
            type="date"
            value={newExpiration}
            onChange={(e) => setNewExpiration(e.target.value)}
            className="w-full px-3 py-2.5 rounded-xl border border-[#E8E2D9] bg-[#FAF7F2] text-sm"
          />
        </div>
        <button
          type="submit"
          className="py-2.5 px-4 rounded-xl bg-[#C85A32] text-white font-semibold hover:bg-[#b04d27] transition-colors text-sm shadow-sm cursor-pointer"
        >
          + Add Pantry
        </button>
      </form>

      {loading && (
        <div className="text-center py-12 text-[#78716C] animate-pulse">
          Loading pantry inventory...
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
            Your pantry is empty
          </h3>
          <p className="text-sm text-[#78716C]">
            Add ingredients above or scan barcodes with the mobile app.
          </p>
        </div>
      )}

      {/* Pantry Sections by Zone */}
      <div className="space-y-6">
        {zones.map((zone) => {
          const zoneItems = grouped[zone.key] || [];
          if (zoneItems.length === 0) return null;

          return (
            <div key={zone.key} className="bg-white rounded-3xl border border-[#E8E2D9] p-6 shadow-sm">
              <h2 className="font-serif font-bold text-lg text-[#1E1B18] mb-4 flex items-center justify-between">
                <span>{zone.label}</span>
                <span className="text-xs font-sans font-normal text-[#78716C] bg-[#FAF7F2] px-2.5 py-1 rounded-full">
                  {zoneItems.length} items
                </span>
              </h2>

              <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4">
                {zoneItems.map((item) => (
                  <div
                    key={item.id}
                    className="p-4 rounded-2xl bg-[#FAF7F2]/60 border border-[#E8E2D9]/60 flex flex-col justify-between"
                  >
                    <div>
                      <div className="flex items-start justify-between gap-2 mb-2">
                        <h3 className="font-serif font-bold text-base text-[#1E1B18]">
                          {item.name}
                        </h3>
                        <span className="text-xs font-medium bg-white px-2 py-0.5 rounded-full border border-[#E8E2D9]">
                          {item.quantity} {item.unit}
                        </span>
                      </div>
                      {item.expirationDate && (
                        <p className="text-xs text-[#78716C] mb-2">
                          Expires: {item.expirationDate}
                        </p>
                      )}
                    </div>

                    <div className="pt-2 border-t border-[#E8E2D9]/40 flex justify-end">
                      <button
                        type="button"
                        onClick={() => handleDelete(item)}
                        className="text-xs text-red-600 hover:text-red-800 font-medium cursor-pointer"
                      >
                        Remove
                      </button>
                    </div>
                  </div>
                ))}
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
}
