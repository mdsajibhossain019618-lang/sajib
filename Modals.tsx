import React from 'react';
import {
  Award,
  Bomb,
  Check,
  Crown,
  Download,
  Flame,
  Gift,
  Home,
  Lightbulb,
  Music,
  Play,
  RotateCcw,
  ShieldCheck,
  ShoppingBag,
  Shuffle,
  Sparkles,
  Star,
  Trophy,
  Undo2,
  Vibrate,
  Volume2,
  WifiOff,
  X,
  Zap,
  Globe,
} from 'lucide-react';
import { DESIGN_TOKENS } from '../design/tokens';
import {
  ACHIEVEMENTS,
  DAILY_REWARD_DAYS,
  SHOP_ITEMS,
} from '../game/constants';
import { Copy } from '../game/i18n';
import { Language, SaveState } from '../game/storage';
import { soundEngine } from '../game/audio';

interface ModalShellProps {
  title: string;
  onClose?: () => void;
  children: React.ReactNode;
  accent?: string;
}

const ModalShell: React.FC<ModalShellProps> = ({ title, onClose, children, accent = '#32AAFF' }) => (
  <div className="fixed inset-0 z-40 flex items-center justify-center p-4 bg-[#0B0721]/72 backdrop-blur-sm animate-screen-in">
    <div
      className="relative w-full max-w-[400px] max-h-[88dvh] flex flex-col rounded-[28px] border border-white/20 overflow-hidden"
      style={{
        background: 'linear-gradient(175deg, #2D2169 0%, #1C1445 100%)',
        boxShadow: DESIGN_TOKENS.shadows.popup,
      }}
    >
      {/* Top specular highlight */}
      <div
        className="h-1.5 w-full shrink-0"
        style={{ background: `linear-gradient(90deg, ${accent}, #FFDC3C, ${accent})` }}
      />
      <div className="flex items-center justify-between px-5 pt-4 pb-3 shrink-0">
        <h3 className="font-display text-xl font-bold text-white tracking-wide">{title}</h3>
        {onClose && (
          <button
            onClick={() => {
              soundEngine.click();
              onClose();
            }}
            className="btn-3d w-9 h-9 rounded-xl bg-white/10 hover:bg-white/20 flex items-center justify-center text-white cursor-pointer"
            aria-label="Close"
          >
            <X className="w-5 h-5" />
          </button>
        )}
      </div>
      <div className="px-5 pb-5 overflow-y-auto prism-scroll">{children}</div>
    </div>
  </div>
);

interface ToggleRowProps {
  icon: React.ReactNode;
  label: string;
  active: boolean;
  onToggle: () => void;
}

const ToggleRow: React.FC<ToggleRowProps> = ({ icon, label, active, onToggle }) => (
  <button
    onClick={() => {
      onToggle();
    }}
    className="btn-3d w-full min-h-[52px] px-4 rounded-2xl bg-[#150E36]/75 border border-white/10 flex items-center justify-between gap-3 cursor-pointer"
  >
    <div className="flex items-center gap-3 text-white font-semibold text-sm">
      <span className="text-[#8AD2FF]">{icon}</span>
      <span>{label}</span>
    </div>
    <div
      className={`w-12 h-7 rounded-full p-1 transition-colors flex items-center ${
        active ? 'bg-[#46D26E] justify-end' : 'bg-white/18 justify-start'
      }`}
    >
      <div className="w-5 h-5 rounded-full bg-white shadow-md" />
    </div>
  </button>
);

export const PauseModal: React.FC<{
  copy: Copy;
  onResume: () => void;
  onRestart: () => void;
  onHome: () => void;
}> = ({ copy, onResume, onRestart, onHome }) => (
  <ModalShell title={copy.paused} onClose={onResume} accent="#32AAFF">
    <div className="flex flex-col gap-3 pt-1">
      <button
        onClick={() => {
          soundEngine.click();
          onResume();
        }}
        className="btn-3d h-13 rounded-2xl flex items-center justify-center gap-2 font-display font-bold text-white cursor-pointer"
        style={{
          background: 'linear-gradient(180deg, #6CE38E 0%, #46D26E 50%, #1F9A45 100%)',
          boxShadow: DESIGN_TOKENS.shadows.btnSuccess,
        }}
      >
        <Play className="w-5 h-5 fill-current" />
        <span>{copy.resume}</span>
      </button>

      <button
        onClick={() => {
          soundEngine.click();
          onRestart();
        }}
        className="btn-3d h-13 rounded-2xl flex items-center justify-center gap-2 font-display font-bold text-white cursor-pointer"
        style={{
          background: 'linear-gradient(180deg, #74C8FF 0%, #32AAFF 50%, #1666C4 100%)',
          boxShadow: DESIGN_TOKENS.shadows.btnPrimary,
        }}
      >
        <RotateCcw className="w-5 h-5" />
        <span>{copy.restart}</span>
      </button>

      <button
        onClick={() => {
          soundEngine.click();
          onHome();
        }}
        className="btn-3d h-13 rounded-2xl flex items-center justify-center gap-2 font-display font-bold text-white bg-[#322670] border border-white/15 cursor-pointer"
        style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
      >
        <Home className="w-5 h-5" />
        <span>{copy.home}</span>
      </button>
    </div>
  </ModalShell>
);

export const SettingsModal: React.FC<{
  save: SaveState;
  copy: Copy;
  downloadingZip: boolean;
  onDownloadZip: () => void;
  onUpdate: (patch: Partial<SaveState>) => void;
  onOpenPrivacy: () => void;
  onClose: () => void;
}> = ({ save, copy, downloadingZip, onDownloadZip, onUpdate, onOpenPrivacy, onClose }) => (
  <ModalShell title={copy.settings} onClose={onClose} accent="#AA64FF">
    <div className="flex flex-col gap-3">
      <ToggleRow
        icon={<Volume2 className="w-5 h-5" />}
        label={copy.soundFx}
        active={save.sound}
        onToggle={() => {
          const next = !save.sound;
          soundEngine.soundOn = next;
          onUpdate({ sound: next });
          if (next) soundEngine.click();
        }}
      />
      <ToggleRow
        icon={<Music className="w-5 h-5" />}
        label={copy.music}
        active={save.music}
        onToggle={() => {
          const next = !save.music;
          soundEngine.setMusicOn(next);
          soundEngine.click();
          onUpdate({ music: next });
        }}
      />
      <ToggleRow
        icon={<Vibrate className="w-5 h-5" />}
        label={copy.vibration}
        active={save.vibration}
        onToggle={() => {
          const next = !save.vibration;
          soundEngine.vibrationOn = next;
          onUpdate({ vibration: next });
          if (next) soundEngine.vibrate(25);
        }}
      />
      <ToggleRow
        icon={<Zap className="w-5 h-5" />}
        label={copy.lowFx}
        active={save.reducedFx}
        onToggle={() => {
          soundEngine.click();
          onUpdate({ reducedFx: !save.reducedFx });
        }}
      />

      {/* Language toggle EN / বাংলা */}
      <div className="min-h-[52px] px-4 rounded-2xl bg-[#150E36]/75 border border-white/10 flex items-center justify-between gap-2">
        <div className="flex items-center gap-3 text-white font-semibold text-sm">
          <Globe className="w-5 h-5 text-[#FFDC3C]" />
          <span>{copy.language}</span>
        </div>
        <div className="flex items-center gap-1 bg-[#2B1F63] p-1 rounded-xl">
          {(['en', 'bn'] as Language[]).map((lng) => (
            <button
              key={lng}
              onClick={() => {
                soundEngine.click();
                onUpdate({ lang: lng });
              }}
              className={`px-3 py-1 rounded-lg text-xs font-bold cursor-pointer transition-colors ${
                save.lang === lng ? 'bg-[#32AAFF] text-white' : 'text-white/70 hover:text-white'
              }`}
            >
              {lng === 'en' ? 'EN' : 'বাংলা'}
            </button>
          ))}
        </div>
      </div>

      <button
        onClick={() => {
          soundEngine.click();
          onDownloadZip();
        }}
        disabled={downloadingZip}
        className="btn-3d mt-1 h-12 rounded-2xl flex items-center justify-center gap-2 font-display font-bold text-sm text-white cursor-pointer disabled:opacity-65"
        style={{
          background: 'linear-gradient(180deg, #6CE38E 0%, #46D26E 50%, #1F9A45 100%)',
          boxShadow: DESIGN_TOKENS.shadows.btnSuccess,
        }}
      >
        <Download className={`w-4 h-4 ${downloadingZip ? 'animate-bounce' : ''}`} />
        <span>{downloadingZip ? copy.downloadingZip : copy.downloadZip}</span>
      </button>

      <button
        onClick={() => {
          soundEngine.click();
          onOpenPrivacy();
        }}
        className="btn-3d h-11 rounded-2xl bg-white/10 hover:bg-white/15 border border-white/15 flex items-center justify-center gap-2 text-sm font-semibold text-[#D6D0F5] cursor-pointer"
      >
        <ShieldCheck className="w-4 h-4 text-[#46D26E]" />
        <span>{copy.privacyPolicy}</span>
      </button>
    </div>
  </ModalShell>
);

export const PrivacyModal: React.FC<{
  copy: Copy;
  lang: Language;
  onClose: () => void;
}> = ({ copy, lang, onClose }) => (
  <ModalShell title={copy.privacyPolicy} onClose={onClose} accent="#46D26E">
    <div className="text-sm text-[#D6D0F5] leading-relaxed space-y-3">
      {lang === 'bn' ? (
        <>
          <p>
            Prism Pop আপনার খেলার অগ্রগতি (সেরা স্কোর, কয়েন, লেভেল, স্টার, সেটিংস এবং স্ট্রিক)
            নিরাপদে আপনার ডিভাইসে সংরক্ষণ করে।
          </p>
          <p>
            এই ওয়েব প্রিভিউ সংস্করণে কোনো ব্যক্তিগত তথ্য বাইরে পাঠানো হয় না। মূল Play Store
            অ্যাপে (com.sajib.prism_pop) Firebase ও AdMob ব্যবহার করা হয় শুধুমাত্র গেম অ্যানালিটিক্স,
            পুশ নোটিফিকেশন এবং বিজ্ঞাপনের জন্য।
          </p>
        </>
      ) : (
        <>
          <p>
            Prism Pop saves your progress (best score, coins, level journey, stars, streaks, and
            preferences) locally on your device so it works seamlessly offline.
          </p>
          <p>
            No personal data is collected in this preview. In the live Play Store Android build
            (com.sajib.prism_pop), Firebase and AdMob are used strictly for anonymous gameplay
            events, optional notifications, and ads.
          </p>
        </>
      )}
      <button
        onClick={onClose}
        className="btn-3d w-full h-11 rounded-2xl bg-[#32AAFF] text-white font-display font-bold mt-2 cursor-pointer"
      >
        {copy.ok}
      </button>
    </div>
  </ModalShell>
);

export const DailyRewardModal: React.FC<{
  copy: Copy;
  streak: number;
  ready: boolean;
  onClaim: (dayIndex: number) => void;
  onClose: () => void;
}> = ({ copy, streak, ready, onClaim, onClose }) => {
  const activeDayIndex = Math.min(6, streak % 7);

  return (
    <ModalShell title={`${copy.daily} · ${copy.streak}: ${streak}`} onClose={onClose} accent="#FFDC3C">
      <div className="grid grid-cols-3 gap-2.5 mb-4">
        {DAILY_REWARD_DAYS.slice(0, 6).map((item, idx) => {
          const isClaimed = idx < activeDayIndex || (idx === activeDayIndex && !ready);
          const isToday = idx === activeDayIndex && ready;
          return (
            <div
              key={item.day}
              className={`rounded-2xl p-3 flex flex-col items-center gap-1 border text-center ${
                isToday
                  ? 'bg-[#FFDC3C]/20 border-[#FFDC3C] ring-2 ring-[#FFDC3C]/40'
                  : isClaimed
                  ? 'bg-[#46D26E]/15 border-[#46D26E]/40'
                  : 'bg-[#150E36]/75 border-white/10'
              }`}
            >
              <span className="text-[11px] font-bold text-[#C8C1EA]">Day {item.day}</span>
              <span className="text-lg font-display font-bold text-[#FFDC3C] tabular-nums">
                +{item.coins}
              </span>
              {isClaimed ? (
                <Check className="w-4 h-4 text-[#46D26E]" />
              ) : (
                <Gift className={`w-4 h-4 ${isToday ? 'text-[#FFDC3C]' : 'text-white/40'}`} />
              )}
            </div>
          );
        })}
      </div>

      {/* Day 7 Mega Bonus Card */}
      <div
        className={`rounded-2xl p-3.5 mb-4 flex items-center justify-between border ${
          activeDayIndex === 6 && ready
            ? 'bg-[#FF5CA8]/20 border-[#FF5CA8] ring-2 ring-[#FF5CA8]/40'
            : 'bg-[#150E36]/75 border-white/10'
        }`}
      >
        <div>
          <div className="text-xs font-bold text-[#FFA3CF]">Day 7 Mega Gift</div>
          <div className="font-display text-lg font-bold text-[#FFDC3C]">+200 Coins & 1 Bomb</div>
        </div>
        <Gift className="w-8 h-8 text-[#FFDC3C]" />
      </div>

      <button
        disabled={!ready}
        onClick={() => onClaim(activeDayIndex)}
        className="btn-3d w-full h-13 rounded-2xl font-display font-bold text-base cursor-pointer disabled:opacity-55 disabled:cursor-not-allowed"
        style={{
          background: ready
            ? 'linear-gradient(180deg, #FFF199 0%, #FFDC3C 48%, #FFA210 100%)'
            : 'rgba(255,255,255,0.12)',
          color: ready ? '#3B2100' : '#FFFFFF',
          boxShadow: ready ? DESIGN_TOKENS.shadows.btnGold : 'none',
        }}
      >
        {ready ? copy.claim : copy.claimed}
      </button>
    </ModalShell>
  );
};

export const ShopModal: React.FC<{
  copy: Copy;
  lang: Language;
  coins: number;
  inventory: SaveState['inventory'];
  onBuy: (itemId: string) => void;
  onClose: () => void;
}> = ({ copy, lang, coins, inventory, onBuy, onClose }) => {
  const iconFor = (k: string) => {
    switch (k) {
      case 'bomb':
        return <Bomb className="w-6 h-6 text-[#FF8A8A]" />;
      case 'shuffle':
        return <Shuffle className="w-6 h-6 text-[#74C8FF]" />;
      case 'undo':
        return <Undo2 className="w-6 h-6 text-[#C4A6FF]" />;
      case 'hint':
        return <Lightbulb className="w-6 h-6 text-[#FFF199]" />;
      default:
        return <ShoppingBag className="w-6 h-6 text-[#FFA3CF]" />;
    }
  };

  return (
    <ModalShell title={copy.shop} onClose={onClose} accent="#FF5CA8">
      <div className="mb-3 flex items-center justify-between text-xs font-semibold text-[#C8C1EA]">
        <span>
          Bomb: <strong className="text-white tabular-nums">{inventory.bomb}</strong> · Shuffle:{' '}
          <strong className="text-white tabular-nums">{inventory.shuffle}</strong> · Undo:{' '}
          <strong className="text-white tabular-nums">{inventory.undo}</strong> · Hint:{' '}
          <strong className="text-white tabular-nums">{inventory.hint}</strong>
        </span>
        <span className="font-display font-bold text-[#FFDC3C] tabular-nums">★ {coins}</span>
      </div>

      <div className="flex flex-col gap-2.5">
        {SHOP_ITEMS.map((item) => {
          const canAfford = coins >= item.price;
          return (
            <div
              key={item.id}
              className="rounded-2xl p-3 bg-[#150E36]/80 border border-white/12 flex items-center justify-between gap-3"
            >
              <div className="flex items-center gap-3 min-w-0">
                <div className="w-11 h-11 rounded-xl bg-white/10 flex items-center justify-center shrink-0">
                  {iconFor(item.icon)}
                </div>
                <div className="min-w-0">
                  <div className="font-display font-bold text-sm text-white">
                    {lang === 'bn' ? item.titleBn : item.titleEn}
                  </div>
                  <div className="text-xs text-[#B8B0DE] truncate">
                    {lang === 'bn' ? item.descBn : item.descEn}
                  </div>
                </div>
              </div>

              <button
                onClick={() => onBuy(item.id)}
                disabled={!canAfford}
                className="btn-3d h-10 px-3.5 rounded-xl font-display font-bold text-xs shrink-0 tabular-nums cursor-pointer disabled:opacity-45"
                style={{
                  background: canAfford
                    ? 'linear-gradient(180deg, #FFF199 0%, #FFDC3C 50%, #FFA210 100%)'
                    : 'rgba(255,255,255,0.12)',
                  color: canAfford ? '#3B2100' : '#FFFFFF',
                  boxShadow: canAfford ? '0 3px 0 #A86F00' : 'none',
                }}
              >
                ★ {item.price}
              </button>
            </div>
          );
        })}
      </div>
    </ModalShell>
  );
};

export const MedalsModal: React.FC<{
  copy: Copy;
  lang: Language;
  save: SaveState;
  onClaimAchievement: (id: string, reward: number) => void;
  onClose: () => void;
}> = ({ copy, lang, save, onClaimAchievement, onClose }) => {
  const iconFor = (k: string) => {
    switch (k) {
      case 'star':
        return <Star className="w-5 h-5 text-[#FFDC3C]" />;
      case 'crown':
        return <Crown className="w-5 h-5 text-[#FFDC3C]" />;
      case 'flame':
        return <Flame className="w-5 h-5 text-[#FF9955]" />;
      case 'zap':
        return <Zap className="w-5 h-5 text-[#32AAFF]" />;
      case 'sparkles':
        return <Sparkles className="w-5 h-5 text-[#FF5CA8]" />;
      default:
        return <Trophy className="w-5 h-5 text-[#46D26E]" />;
    }
  };

  return (
    <ModalShell title={copy.medals} onClose={onClose} accent="#46D26E">
      {/* Compact Stats Header */}
      <div className="grid grid-cols-3 gap-2 mb-4 text-center">
        <div className="rounded-xl bg-[#150E36]/75 py-2 px-1 border border-white/10">
          <div className="text-[11px] text-[#B8B0DE]">{copy.best}</div>
          <div className="font-display text-base font-bold text-[#FFDC3C] tabular-nums">{save.best}</div>
        </div>
        <div className="rounded-xl bg-[#150E36]/75 py-2 px-1 border border-white/10">
          <div className="text-[11px] text-[#B8B0DE]">{copy.level}</div>
          <div className="font-display text-base font-bold text-[#32AAFF] tabular-nums">{save.adventureLevel}</div>
        </div>
        <div className="rounded-xl bg-[#150E36]/75 py-2 px-1 border border-white/10">
          <div className="text-[11px] text-[#B8B0DE]">{copy.streak}</div>
          <div className="font-display text-base font-bold text-[#46D26E] tabular-nums">{save.dailyStreak}</div>
        </div>
      </div>

      <div className="flex flex-col gap-2.5">
        {ACHIEVEMENTS.map((a) => {
          const unlocked = save.achievements.includes(a.id);
          const claimed = save.claimedAchievements.includes(a.id);
          return (
            <div
              key={a.id}
              className={`rounded-2xl p-3 flex items-center justify-between gap-3 border ${
                unlocked ? 'bg-[#46D26E]/12 border-[#46D26E]/35' : 'bg-[#150E36]/70 border-white/10 opacity-75'
              }`}
            >
              <div className="flex items-center gap-3 min-w-0">
                <div className="w-10 h-10 rounded-xl bg-white/10 flex items-center justify-center shrink-0">
                  {iconFor(a.icon)}
                </div>
                <div className="min-w-0">
                  <div className="font-display font-bold text-sm text-white">
                    {lang === 'bn' ? a.titleBn : a.titleEn}
                  </div>
                  <div className="text-xs text-[#C8C1EA] truncate">
                    {lang === 'bn' ? a.descBn : a.descEn}
                  </div>
                </div>
              </div>

              {claimed ? (
                <Award className="w-5 h-5 text-[#46D26E] shrink-0" />
              ) : unlocked ? (
                <button
                  onClick={() => onClaimAchievement(a.id, a.reward)}
                  className="btn-3d h-9 px-3 rounded-xl font-display font-bold text-xs text-[#3B2100] shrink-0 cursor-pointer tabular-nums"
                  style={{
                    background: 'linear-gradient(180deg, #FFF199 0%, #FFDC3C 100%)',
                    boxShadow: '0 3px 0 #A86F00',
                  }}
                >
                  +{a.reward}
                </button>
              ) : (
                <span className="text-xs font-bold text-white/40 shrink-0 tabular-nums">+{a.reward}</span>
              )}
            </div>
          );
        })}
      </div>
    </ModalShell>
  );
};

export const WinModal: React.FC<{
  copy: Copy;
  level: number;
  score: number;
  stars: number;
  rewardCoins: number;
  onNext: () => void;
  onHome: () => void;
}> = ({ copy, level, score, stars, rewardCoins, onNext, onHome }) => (
  <ModalShell title={copy.levelComplete} accent="#FFDC3C">
    <div className="flex flex-col items-center text-center gap-4 pt-1">
      {/* Sequential 1–3 Star Pop */}
      <div className="flex items-center justify-center gap-3 py-1">
        {[1, 2, 3].map((s, idx) => (
          <div
            key={s}
            className={s <= stars ? 'animate-star-pop opacity-0' : ''}
            style={{ animationDelay: `${idx * 220}ms` }}
          >
            <Star
              className={`${idx === 1 ? 'w-14 h-14 -mt-3' : 'w-11 h-11'} ${
                s <= stars
                  ? 'fill-[#FFDC3C] text-[#FFDC3C] drop-shadow-[0_4px_12px_rgba(255,220,60,0.65)]'
                  : 'fill-white/10 text-white/25'
              }`}
            />
          </div>
        ))}
      </div>

      <div className="grid grid-cols-2 gap-3 w-full">
        <div className="rounded-2xl bg-[#150E36]/80 p-3 border border-white/10">
          <div className="text-xs text-[#C8C1EA]">{copy.level} {level}</div>
          <div className="font-display text-2xl font-bold text-white tabular-nums">{score}</div>
        </div>
        <div className="rounded-2xl bg-[#150E36]/80 p-3 border border-[#FFDC3C]/35">
          <div className="text-xs text-[#FFDC3C]">Bonus Coins</div>
          <div className="font-display text-2xl font-bold text-[#FFDC3C] tabular-nums">
            +{rewardCoins}
          </div>
        </div>
      </div>

      <button
        onClick={() => {
          soundEngine.click();
          onNext();
        }}
        className="btn-3d gloss-sweep relative overflow-hidden w-full h-13 rounded-2xl font-display text-lg font-bold text-white cursor-pointer"
        style={{
          background: 'linear-gradient(180deg, #6CE38E 0%, #46D26E 50%, #1F9A45 100%)',
          boxShadow: DESIGN_TOKENS.shadows.btnSuccess,
        }}
      >
        {copy.nextLevel}
      </button>

      <button
        onClick={() => {
          soundEngine.click();
          onHome();
        }}
        className="btn-3d w-full h-12 rounded-2xl bg-[#322670] border border-white/15 font-display font-bold text-sm text-white flex items-center justify-center gap-2 cursor-pointer"
        style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
      >
        <Home className="w-4 h-4" />
        <span>{copy.home}</span>
      </button>
    </div>
  </ModalShell>
);

export const LoseModal: React.FC<{
  copy: Copy;
  score: number;
  best: number;
  secondChanceUsed: boolean;
  onRetry: () => void;
  onExtraChance: () => void;
  onHome: () => void;
}> = ({ copy, score, best, secondChanceUsed, onRetry, onExtraChance, onHome }) => (
  <ModalShell title={copy.outOfSpace} accent="#FF5C5C">
    <div className="flex flex-col items-center text-center gap-4 pt-1">
      <p className="text-sm text-[#D6D0F5] max-w-[280px]">{copy.keepGoing}</p>

      <div className="grid grid-cols-2 gap-3 w-full">
        <div className="rounded-2xl bg-[#150E36]/80 p-3 border border-white/10">
          <div className="text-xs text-[#C8C1EA]">{copy.score}</div>
          <div className="font-display text-2xl font-bold text-white tabular-nums">{score}</div>
        </div>
        <div className="rounded-2xl bg-[#150E36]/80 p-3 border border-[#FFDC3C]/30">
          <div className="text-xs text-[#FFDC3C]">{copy.best}</div>
          <div className="font-display text-2xl font-bold text-[#FFDC3C] tabular-nums">{best}</div>
        </div>
      </div>

      {!secondChanceUsed && (
        <button
          onClick={() => {
            soundEngine.click();
            onExtraChance();
          }}
          className="btn-3d w-full h-13 rounded-2xl font-display font-bold text-base text-[#3B2100] flex items-center justify-center gap-2 cursor-pointer"
          style={{
            background: 'linear-gradient(180deg, #FFF199 0%, #FFDC3C 48%, #FFA210 100%)',
            boxShadow: DESIGN_TOKENS.shadows.btnGold,
          }}
        >
          <Sparkles className="w-5 h-5" />
          <span>{copy.extraChance}</span>
        </button>
      )}

      <button
        onClick={() => {
          soundEngine.click();
          onRetry();
        }}
        className="btn-3d w-full h-13 rounded-2xl font-display font-bold text-base text-white flex items-center justify-center gap-2 cursor-pointer"
        style={{
          background: 'linear-gradient(180deg, #74C8FF 0%, #32AAFF 50%, #1666C4 100%)',
          boxShadow: DESIGN_TOKENS.shadows.btnPrimary,
        }}
      >
        <RotateCcw className="w-5 h-5" />
        <span>{copy.retry}</span>
      </button>

      <button
        onClick={() => {
          soundEngine.click();
          onHome();
        }}
        className="btn-3d w-full h-11 rounded-2xl bg-[#322670] border border-white/15 font-display font-bold text-sm text-white flex items-center justify-center gap-2 cursor-pointer"
      >
        <Home className="w-4 h-4" />
        <span>{copy.home}</span>
      </button>
    </div>
  </ModalShell>
);

export const OfflineModal: React.FC<{ copy: Copy; onClose: () => void }> = ({ copy, onClose }) => (
  <ModalShell title={copy.offlineTitle} onClose={onClose} accent="#FFAA28">
    <div className="flex flex-col items-center text-center gap-4">
      <div className="w-16 h-16 rounded-2xl bg-[#FFAA28]/20 border border-[#FFAA28]/40 flex items-center justify-center">
        <WifiOff className="w-8 h-8 text-[#FFAA28]" />
      </div>
      <p className="text-sm text-[#D6D0F5]">{copy.offlineMsg}</p>
      <button
        onClick={() => {
          soundEngine.click();
          onClose();
        }}
        className="btn-3d w-full h-12 rounded-2xl bg-[#32AAFF] text-white font-display font-bold cursor-pointer"
        style={{ boxShadow: DESIGN_TOKENS.shadows.btnPrimary }}
      >
        {copy.ok}
      </button>
    </div>
  </ModalShell>
);

export const ExitConfirmModal: React.FC<{
  copy: Copy;
  onStay: () => void;
  onLeave: () => void;
}> = ({ copy, onStay, onLeave }) => (
  <ModalShell title={copy.exitTitle} onClose={onStay} accent="#FF5C5C">
    <div className="flex flex-col gap-3 text-center">
      <p className="text-sm text-[#D6D0F5] mb-2">{copy.exitMsg}</p>
      <button
        onClick={() => {
          soundEngine.click();
          onStay();
        }}
        className="btn-3d w-full h-12 rounded-2xl font-display font-bold text-white cursor-pointer"
        style={{
          background: 'linear-gradient(180deg, #6CE38E 0%, #46D26E 50%, #1F9A45 100%)',
          boxShadow: DESIGN_TOKENS.shadows.btnSuccess,
        }}
      >
        {copy.stay}
      </button>
      <button
        onClick={() => {
          soundEngine.click();
          onLeave();
        }}
        className="btn-3d w-full h-11 rounded-2xl bg-white/10 border border-white/15 font-display font-bold text-sm text-white cursor-pointer"
      >
        {copy.leave}
      </button>
    </div>
  </ModalShell>
);
