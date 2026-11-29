import React, { useState, useEffect, useMemo } from 'react';
import { useSimulationData, SimOrder, SimTable } from './useSimulationData';
import { SimulationEventBus } from './SimulationEventBus';
import { PixiSimulation } from './PixiSimulation';
import { SpriteSettingsDialog } from './SpriteSettingsDialog';
import { Button } from '@/components/ui/button';
import {
  Volume2,
  VolumeX,
  Play,
  Pause,
  Settings,
  History,
  Tv,
  Maximize2,
  Minimize2,
  Plus,
  Flame,
  ChefHat,
  UserCheck,
} from 'lucide-react';
import { useTheme } from '@/hooks/useTheme';
import { supabase } from '@/integrations/supabase/client';
import type { CharacterRole } from './spriteDefinitions';
import { defaultSpriteConfigs } from './spriteDefinitions';
import { useReplayData } from './useReplayData';
import { ReplayController } from './ReplayController';
import { ReplayTimeline } from './ReplayTimeline';

interface RestaurantSimulationProps {
  onSelectTable?: (tableId: string) => void;
  initialGuestMode?: boolean;
}

export const RestaurantSimulation: React.FC<RestaurantSimulationProps> = ({
  onSelectTable,
  initialGuestMode = false,
}) => {
  const { actualTheme } = useTheme();
  const isDark = actualTheme === 'dark';

  const [activeBranchId, setActiveBranchId] = useState<string | null>(null);
  const [activeBranchName, setActiveBranchName] = useState<string>('Active Branch');
  const [isDemoMode, setIsDemoMode] = useState<boolean>(false);
  const [authReady, setAuthReady] = useState<boolean>(false);
  const [demoOrdersOverride, setDemoOrdersOverride] = useState<SimOrder[] | null>(null);

  const [volume, setVolume] = useState<number>(0.4);
  const [isPaused, setIsPaused] = useState<boolean>(false);
  const [isGuestDisplay, setIsGuestDisplay] = useState<boolean>(initialGuestMode);
  const [showSettings, setShowSettings] = useState<boolean>(false);
  const [customSpriteUrls, setCustomSpriteUrls] = useState<Partial<Record<CharacterRole, string>>>({});
  const [hudTick, setHudTick] = useState(0);

  const [isReplayMode, setIsReplayMode] = useState<boolean>(false);
  const replayController = useMemo(() => new ReplayController(), []);

  useEffect(() => {
    let cancelled = false;
    const detectMode = async () => {
      try {
        const {
          data: { user },
        } = await supabase.auth.getUser();
        if (cancelled) return;
        if (!user) {
          setIsDemoMode(true);
          return;
        }

        const { data: profile } = await supabase
          .from('profiles')
          .select('restaurant_id')
          .eq('id', user.id)
          .single();

        if (cancelled) return;
        if (profile?.restaurant_id) {
          setIsDemoMode(false);
          setActiveBranchId(profile.restaurant_id);
          const { data: rest } = await supabase
            .from('restaurants')
            .select('name')
            .eq('id', profile.restaurant_id)
            .single();
          if (!cancelled && rest?.name) setActiveBranchName(rest.name);
        } else {
          setIsDemoMode(true);
        }
      } catch {
        if (!cancelled) setIsDemoMode(true);
      } finally {
        if (!cancelled) setAuthReady(true);
      }
    };
    detectMode();
    return () => {
      cancelled = true;
    };
  }, []);

  const {
    tables: liveTables,
    layoutObjects,
    orders: fetchedOrders,
    staff,
    loading: liveLoading,
  } = useSimulationData(
    isReplayMode ? undefined : activeBranchId ?? undefined,
    isDemoMode,
    authReady
  );

  const activeOrders = useMemo(
    () => (isDemoMode && demoOrdersOverride ? demoOrdersOverride : fetchedOrders),
    [isDemoMode, demoOrdersOverride, fetchedOrders]
  );

  const staffMetaMap = useMemo(
    () => new Map(staff.map((s) => [s.id, s])),
    [staff]
  );

  const { timeline, isLoading: replayLoading, selectedDate, setSelectedDate } =
    useReplayData(activeBranchId, isDemoMode || !authReady);

  const eventBus = useMemo(() => new SimulationEventBus(), []);

  // Re-render HUD when EventBus emits activity or timer ticks
  useEffect(() => {
    eventBus.setHudListener(() => setHudTick((n) => n + 1));
    const timer = setInterval(() => setHudTick((n) => n + 1), 1000);
    return () => {
      eventBus.setHudListener(undefined);
      clearInterval(timer);
    };
  }, [eventBus]);

  // Initialize characters whenever staff/layout changes (or after replay reset/exit)
  useEffect(() => {
    if (isReplayMode || !authReady) return;
    if (layoutObjects.length > 0 && staff.length > 0) {
      eventBus.initCharacters(staff, layoutObjects, liveTables);
    }
  }, [isReplayMode, authReady, layoutObjects, staff, liveTables, eventBus]);

  // Apply custom sprites after characters exist or sprite settings change
  useEffect(() => {
    if (!eventBus) return;
    eventBus.characters.forEach((char) => {
      const url = customSpriteUrls[char.role as CharacterRole];
      if (url) {
        const img = new Image();
        img.crossOrigin = 'anonymous';
        img.onload = () => {
          char.config.customImage = img;
        };
        img.src = url;
      } else {
        char.config = { ...defaultSpriteConfigs[char.role as CharacterRole] };
      }
    });
  }, [customSpriteUrls, staff, layoutObjects, isReplayMode, eventBus]);

  // Sync live state to EventBus
  useEffect(() => {
    if (isReplayMode || !authReady) return;
    if (!liveLoading && layoutObjects.length > 0) {
      if (staff.length > 0 && eventBus.characters.length === 0) {
        eventBus.initCharacters(staff, layoutObjects, liveTables);
      }
      if (!isPaused) {
        eventBus.updateState(liveTables, activeOrders);
      }
    }
  }, [authReady, liveTables, activeOrders, layoutObjects, staff, liveLoading, eventBus, isPaused, isReplayMode]);

  // Sync replay state
  useEffect(() => {
    if (!isReplayMode) return;
    const handleReplayUpdate = (snap: any) => {
      eventBus.applySnapshot(snap, liveTables);
    };
    replayController.addListener(handleReplayUpdate);
    return () => replayController.removeListener(handleReplayUpdate);
  }, [isReplayMode, replayController, eventBus, liveTables]);

  const toggleReplayMode = () => {
    eventBus.resetForReplay();
    if (isReplayMode) {
      replayController.stop();
      if (authReady && layoutObjects.length > 0 && staff.length > 0) {
        eventBus.initCharacters(staff, layoutObjects, liveTables);
        if (!liveLoading && !isPaused) {
          eventBus.updateState(liveTables, activeOrders);
        }
      }
    }
    setIsReplayMode(!isReplayMode);
  };

  // Interactive demo order simulator (lets user trigger Waiter -> Kitchen -> Serve cycle immediately)
  const simulateDemoOrder = () => {
    const base = activeOrders.slice();
    const candidateTables = liveTables.map((t) => t.name);
    const unused = candidateTables.find(
      (name) => !base.some((o) => o.table_number === name)
    );
    const targetName = unused || candidateTables[0] || 'Table 1';
    const newOrder: SimOrder = {
      id: `demo-${Date.now()}`,
      table_number: targetName,
      status: 'new',
      created_at: new Date().toISOString(),
      items: [
        { name: 'Signature Pizza', quantity: 1 },
        { name: 'Cold Coffee', quantity: 2 },
      ],
    };
    setDemoOrdersOverride([...base, newOrder]);
  };

  const advanceDemoOrders = () => {
    const base = activeOrders.slice();
    const updated = base
      .map((o) => {
        if (o.status === 'new') return { ...o, status: 'preparing' };
        if (o.status === 'preparing') return { ...o, status: 'ready' };
        return null; // ready -> served (removed)
      })
      .filter(Boolean) as SimOrder[];
    setDemoOrdersOverride(updated);
  };

  const staffActors = eventBus.characters.filter(
    (c) => c.role === 'waiter' || c.role === 'chef' || c.role === 'manager'
  );
  const currentLoading = !authReady || (isReplayMode ? replayLoading : liveLoading);

  // Keep hudTick referenced so ESLint doesn't prune reactive timer updates
  void hudTick;

  return (
    <div
      className={
        isGuestDisplay
          ? 'fixed inset-0 z-50 bg-slate-950 p-3 flex flex-col gap-3'
          : 'w-full h-full min-h-[620px] flex flex-col space-y-3'
      }
    >
      {/* Game Top Bar */}
      <div className="flex flex-wrap justify-between items-center gap-2 bg-white/95 dark:bg-[#131F35] px-4 py-2.5 rounded-2xl border border-amber-200/80 dark:border-slate-800 shadow-sm">
        <div className="flex items-center gap-3">
          <h2 className="text-base sm:text-lg font-extrabold flex items-center gap-2 text-amber-950 dark:text-white">
            🍽️ {isGuestDisplay ? `${activeBranchName} — Live Kitchen & Floor` : isReplayMode ? 'Replay Simulation' : 'Live Restaurant Game'}
          </h2>
          {!isReplayMode && (
            <span
              className={`text-xs px-2.5 py-0.5 rounded-full font-semibold ${
                isDemoMode
                  ? 'bg-amber-100 text-amber-800 dark:bg-amber-900/40 dark:text-amber-300'
                  : 'bg-emerald-100 text-emerald-800 dark:bg-emerald-900/40 dark:text-emerald-300'
              }`}
            >
              {isDemoMode ? 'Demo Rush' : `Live · ${activeBranchName}`}
            </span>
          )}
          <span className="hidden md:inline-flex items-center gap-1 text-xs font-semibold px-2.5 py-0.5 rounded-full bg-orange-100 text-orange-800 dark:bg-orange-900/40 dark:text-orange-300">
            <Flame className="w-3.5 h-3.5" />
            {activeOrders.length} Active Orders
          </span>
        </div>

        <div className="flex flex-wrap items-center gap-1.5">
          {isDemoMode && !isReplayMode && !isGuestDisplay && (
            <>
              <Button
                variant="outline"
                size="sm"
                onClick={simulateDemoOrder}
                className="gap-1.5 text-xs bg-emerald-50 border-emerald-200 text-emerald-700 hover:bg-emerald-100"
              >
                <Plus className="w-3.5 h-3.5" />
                New Order
              </Button>
              <Button
                variant="outline"
                size="sm"
                onClick={advanceDemoOrders}
                className="gap-1.5 text-xs bg-amber-50 border-amber-200 text-amber-700 hover:bg-amber-100"
              >
                <Flame className="w-3.5 h-3.5" />
                Next Stage
              </Button>
            </>
          )}

          <Button
            variant={isGuestDisplay ? 'default' : 'outline'}
            size="sm"
            onClick={() => setIsGuestDisplay((v) => !v)}
            className="gap-1.5 text-xs"
            title="Customer-facing TV display"
          >
            {isGuestDisplay ? <Minimize2 className="w-3.5 h-3.5" /> : <Tv className="w-3.5 h-3.5" />}
            {isGuestDisplay ? 'Exit TV' : 'Customer TV'}
          </Button>

          {!isReplayMode && !isGuestDisplay && (
            <Button
              variant="outline"
              size="sm"
              onClick={toggleReplayMode}
              className="gap-1.5 text-xs text-indigo-600 dark:text-indigo-400"
            >
              <History className="w-3.5 h-3.5" />
              Replay
            </Button>
          )}

          <Button
            variant="outline"
            size="sm"
            onClick={() => setVolume((v) => (v === 0 ? 0.4 : 0))}
            title={volume === 0 ? 'Unmute' : 'Mute'}
          >
            {volume === 0 ? (
              <VolumeX className="w-4 h-4 text-slate-500" />
            ) : (
              <Volume2 className="w-4 h-4 text-orange-500" />
            )}
          </Button>

          {!isReplayMode && !isGuestDisplay && (
            <Button
              variant="outline"
              size="sm"
              onClick={() => setIsPaused(!isPaused)}
              title={isPaused ? 'Resume' : 'Pause'}
            >
              {isPaused ? (
                <Play className="w-4 h-4 text-green-500" />
              ) : (
                <Pause className="w-4 h-4 text-slate-500" />
              )}
            </Button>
          )}

          {!isGuestDisplay && (
            <Button
              variant="outline"
              size="sm"
              title="Character Sprite Settings"
              onClick={() => setShowSettings(true)}
            >
              <Settings className="w-4 h-4" />
            </Button>
          )}
        </div>
      </div>

      {/* Game Viewport + Overlay HUD */}
      <div className="flex-1 rounded-2xl overflow-hidden shadow-lg border-2 border-amber-300/60 dark:border-slate-800 relative min-h-[560px]">
        {currentLoading ? (
          <div className="absolute inset-0 flex flex-col items-center justify-center bg-amber-50 dark:bg-slate-900 z-20 gap-3">
            <div className="animate-spin w-8 h-8 border-4 border-orange-500 border-t-transparent rounded-full" />
            <p className="text-sm font-medium text-muted-foreground">Loading live restaurant floor…</p>
          </div>
        ) : (
          <PixiSimulation
            tables={liveTables}
            layoutObjects={layoutObjects}
            orders={activeOrders}
            eventBus={eventBus}
            volume={volume}
            isDark={isDark}
            isReplayMode={isReplayMode}
            onSelectTable={(t: SimTable) => onSelectTable?.(t.id)}
          />
        )}

        {/* TOP-LEFT HUD: Active Kitchen Ticket Cards (Game Style) */}
        {!currentLoading && (
          <div className="absolute top-3 left-3 z-10 flex flex-wrap gap-2 max-w-[66%] pointer-events-none">
            {activeOrders.slice(0, 5).map((ord) => {
              const elapsedSec = ord.created_at
                ? Math.max(0, Math.floor((Date.now() - new Date(ord.created_at).getTime()) / 1000))
                : 45;
              const mins = Math.floor(elapsedSec / 60);
              const secs = elapsedSec % 60;
              const pct = Math.min(1, elapsedSec / (15 * 60));
              const ringColor =
                ord.status === 'ready'
                  ? '#10b981'
                  : elapsedSec > 15 * 60
                  ? '#ef4444'
                  : ord.status === 'preparing'
                  ? '#f59e0b'
                  : '#3b82f6';
              const statusText =
                ord.status === 'ready'
                  ? 'Serving'
                  : ord.status === 'preparing'
                  ? 'Cooking'
                  : 'Taking';
              const firstItem = ord.items?.[0]?.name;
              const extraCount = (ord.items?.length || 0) - 1;
              const itemSummary = firstItem
                ? `${firstItem.slice(0, 14)}${extraCount > 0 ? ` +${extraCount}` : ''}`
                : null;

              return (
                <div
                  key={ord.id}
                  className="bg-[#fff7e6]/95 dark:bg-slate-900/95 border-2 border-[#b45309]/50 dark:border-slate-700 rounded-xl px-2.5 py-1.5 shadow-md flex items-center gap-2 backdrop-blur-sm"
                >
                  <svg className="w-8 h-8 -rotate-90 shrink-0" viewBox="0 0 28 28">
                    <circle
                      cx="14"
                      cy="14"
                      r="10"
                      fill="none"
                      stroke="#fde68a"
                      strokeWidth="3.5"
                    />
                    <circle
                      cx="14"
                      cy="14"
                      r="10"
                      fill="none"
                      stroke={ringColor}
                      strokeWidth="3.5"
                      strokeDasharray={62.8}
                      strokeDashoffset={62.8 * (1 - Math.max(0.14, pct))}
                      strokeLinecap="round"
                    />
                  </svg>
                  <div className="leading-tight min-w-0">
                    <div className="text-[11px] font-extrabold text-amber-950 dark:text-white flex items-center gap-1">
                      <span>{ord.table_number}</span>
                      {ord.server_name && (
                        <span className="text-[9px] font-semibold px-1 py-0 rounded bg-amber-200/70 text-amber-900 truncate max-w-[68px]">
                          {ord.server_name.split(' ')[0]}
                        </span>
                      )}
                    </div>
                    <div className="text-[10px] font-bold" style={{ color: ringColor }}>
                      {statusText} · {mins}:{String(secs).padStart(2, '0')}
                    </div>
                    {itemSummary && (
                      <div className="text-[9px] text-amber-900/75 dark:text-slate-400 truncate max-w-[115px]">
                        {itemSummary}
                      </div>
                    )}
                  </div>
                </div>
              );
            })}
            {activeOrders.length === 0 && (
              <div className="bg-[#fff7e6]/95 dark:bg-slate-900/90 border-2 border-[#b45309]/35 rounded-xl px-3 py-1.5 text-xs font-bold text-amber-950 dark:text-slate-200 shadow">
                ✨ Floor Ready — waiting for orders
              </div>
            )}
          </div>
        )}

        {/* RIGHT HUD: Who is Working Where (Staff Roster Rail) */}
        {!currentLoading && staffActors.length > 0 && (
          <div className="hidden sm:flex flex-col gap-1.5 absolute top-3 right-3 z-10 w-52 pointer-events-none">
            <div className="bg-[#fff7e6]/95 dark:bg-slate-900/95 border-2 border-[#b45309]/50 dark:border-slate-700 rounded-xl p-2 shadow-md backdrop-blur-sm">
              <div className="text-[10px] font-extrabold uppercase tracking-wider text-amber-900 dark:text-amber-400 mb-1.5 flex items-center justify-between gap-1">
                <span className="flex items-center gap-1">
                  <UserCheck className="w-3 h-3" />
                  Live Staff ({staffActors.length})
                </span>
              </div>
              <div className="space-y-1.5">
                {staffActors.slice(0, 6).map((actor) => {
                  const meta = staffMetaMap.get(actor.id);
                  const photoUrl = meta?.photoUrl;
                  const roleTag =
                    meta?.positionLabel ||
                    (actor.role === 'chef' ? 'Chef' : actor.role === 'manager' ? 'Lead' : 'Staff');

                  return (
                    <div
                      key={actor.id}
                      className="flex items-center gap-2 bg-white/90 dark:bg-slate-800/90 rounded-lg px-2 py-1 border border-amber-300/60 dark:border-slate-700"
                    >
                      <div className="relative shrink-0">
                        {photoUrl ? (
                          <img
                            src={photoUrl}
                            alt={actor.name}
                            className="w-7 h-7 rounded-full object-cover border border-amber-400"
                          />
                        ) : (
                          <div
                            className={`w-7 h-7 rounded-full flex items-center justify-center text-white text-[11px] font-extrabold ${
                              actor.role === 'chef' ? 'bg-orange-500' : 'bg-sky-600'
                            }`}
                          >
                            {actor.role === 'chef' ? (
                              <ChefHat className="w-3.5 h-3.5" />
                            ) : (
                              actor.name.charAt(0).toUpperCase()
                            )}
                          </div>
                        )}
                        {meta?.isClockedIn && (
                          <span
                            className="absolute -bottom-0.5 -right-0.5 w-2.5 h-2.5 rounded-full bg-emerald-500 border-2 border-white"
                            title="Clocked In"
                          />
                        )}
                      </div>
                      <div className="min-w-0 flex-1 leading-tight">
                        <div className="flex items-center justify-between gap-1">
                          <span className="text-[11px] font-bold truncate text-slate-900 dark:text-white">
                            {actor.name}
                          </span>
                          <span className="text-[8.5px] font-bold px-1 rounded bg-amber-100 text-amber-900 dark:bg-slate-700 dark:text-slate-200 shrink-0">
                            {roleTag}
                          </span>
                        </div>
                        <div className="text-[9.5px] font-semibold truncate text-amber-700 dark:text-amber-300">
                          {actor.taskStatus}
                        </div>
                      </div>
                    </div>
                  );
                })}
              </div>
            </div>
          </div>
        )}

        {/* BOTTOM-LEFT HUD: Live Action Feed */}
        {!currentLoading && eventBus.activities.length > 0 && (
          <div className="hidden md:flex flex-col gap-1 absolute bottom-3 left-3 z-10 max-w-xs pointer-events-none">
            {eventBus.activities.slice(0, 3).map((act) => (
              <div
                key={act.id}
                className="bg-black/65 text-white text-[11px] font-medium px-2.5 py-1 rounded-lg backdrop-blur-sm shadow"
              >
                {act.text}
              </div>
            ))}
          </div>
        )}
      </div>

      {isReplayMode && (
        <ReplayTimeline
          controller={replayController}
          timeline={timeline}
          isLoading={replayLoading}
          selectedDate={selectedDate}
          onDateChange={setSelectedDate}
          onExitReplay={toggleReplayMode}
        />
      )}

      <SpriteSettingsDialog
        open={showSettings}
        onClose={() => setShowSettings(false)}
        restaurantId={activeBranchId}
        onSpritesChanged={setCustomSpriteUrls}
      />
    </div>
  );
};
