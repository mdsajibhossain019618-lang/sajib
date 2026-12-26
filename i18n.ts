import { Language } from './storage';

export interface Copy {
  playAdventure: string;
  playClassic: string;
  daily: string;
  shop: string;
  medals: string;
  spin: string;
  moreGames: string;
  settings: string;
  best: string;
  score: string;
  level: string;
  lines: string;
  moves: string;
  left: string;
  hint: string;
  undo: string;
  bomb: string;
  shuffle: string;
  restart: string;
  pause: string;
  paused: string;
  resume: string;
  home: string;
  nextLevel: string;
  retry: string;
  extraChance: string;
  levelComplete: string;
  outOfSpace: string;
  keepGoing: string;
  soundFx: string;
  music: string;
  vibration: string;
  lowFx: string;
  language: string;
  privacyPolicy: string;
  claim: string;
  claimed: string;
  buy: string;
  notEnoughCoins: string;
  tutorialHint: string;
  bombPrompt: string;
  cancel: string;
  streak: string;
  offlineTitle: string;
  offlineMsg: string;
  ok: string;
  exitTitle: string;
  exitMsg: string;
  stay: string;
  leave: string;
  adBannerPlaceholder: string;
  spinNow: string;
  spinning: string;
  searchGames: string;
  journeyMap: string;
  iceLeft: string;
  reliefTag: string;
  loading: string;
  back: string;
  downloadZip: string;
  downloadingZip: string;
  zipReady: string;
  zipError: string;
}

const EN: Copy = {
  playAdventure: 'Play Adventure',
  playClassic: 'Classic Mode',
  daily: 'Daily',
  shop: 'Shop',
  medals: 'Medals',
  spin: 'Spin',
  moreGames: 'More Games',
  settings: 'Settings',
  best: 'Best',
  score: 'Score',
  level: 'Level',
  lines: 'Lines',
  moves: 'Moves',
  left: 'left',
  hint: 'Hint',
  undo: 'Undo',
  bomb: 'Bomb',
  shuffle: 'Shuffle',
  restart: 'Restart',
  pause: 'Pause',
  paused: 'Game Paused',
  resume: 'Resume',
  home: 'Home',
  nextLevel: 'Next Level',
  retry: 'Try Again',
  extraChance: 'Extra Chance (Ad)',
  levelComplete: 'Level Complete!',
  outOfSpace: 'So Close!',
  keepGoing: 'Every try makes you sharper. Jump back in!',
  soundFx: 'Sound Effects',
  music: 'Music',
  vibration: 'Vibration',
  lowFx: 'Smooth Mode (Low FX)',
  language: 'Language',
  privacyPolicy: 'Privacy Policy',
  claim: 'Claim',
  claimed: 'Claimed',
  buy: 'Buy',
  notEnoughCoins: 'Need more coins',
  tutorialHint: 'Drag or tap the highlighted block to complete the row!',
  bombPrompt: 'Tap any cell on the board to blast 5 cells!',
  cancel: 'Cancel',
  streak: 'Streak',
  offlineTitle: 'You are Offline',
  offlineMsg: 'No worries! Prism Pop saves your progress on your device and works offline.',
  ok: 'Got it',
  exitTitle: 'Leave this run?',
  exitMsg: 'Your current board progress in this round will reset.',
  stay: 'Keep Playing',
  leave: 'Go Home',
  adBannerPlaceholder: 'Banner Ad Safe Area',
  spinNow: 'Spin for Prizes',
  spinning: 'Spinning...',
  searchGames: 'Search games...',
  journeyMap: 'Adventure Map',
  iceLeft: 'Ice',
  reliefTag: 'Bonus Breather',
  loading: 'Loading crystals...',
  back: 'Back',
  downloadZip: 'Download Android ZIP (v1.0.8)',
  downloadingZip: 'Preparing ZIP...',
  zipReady: 'ZIP download started!',
  zipError: 'Download failed. Please try again.',
};

const BN: Copy = {
  playAdventure: 'অ্যাডভেঞ্চার খেলুন',
  playClassic: 'ক্লাসিক মোড',
  daily: 'ডেইলি',
  shop: 'শপ',
  medals: 'মেডেল',
  spin: 'স্পিন',
  moreGames: 'আরও গেম',
  settings: 'সেটিংস',
  best: 'সেরা',
  score: 'স্কোর',
  level: 'লেভেল',
  lines: 'লাইন',
  moves: 'চাল',
  left: 'বাকি',
  hint: 'হিন্ট',
  undo: 'আনডু',
  bomb: 'বোমা',
  shuffle: 'শাফেল',
  restart: 'আবার',
  pause: 'বিরতি',
  paused: 'খেলা থামানো আছে',
  resume: 'চালিয়ে যান',
  home: 'হোম',
  nextLevel: 'পরের লেভেল',
  retry: 'আবার চেষ্টা করুন',
  extraChance: 'বাড়তি সুযোগ (Ad)',
  levelComplete: 'লেভেল সম্পন্ন!',
  outOfSpace: 'খুব কাছাকাছি!',
  keepGoing: 'আর একটু হলেই হতো! আবার চেষ্টা করুন।',
  soundFx: 'সাউন্ড ইফেক্ট',
  music: 'মিউজিক',
  vibration: 'ভাইব্রেশন',
  lowFx: 'স্মুথ মোড (কম ইফেক্ট)',
  language: 'ভাষা',
  privacyPolicy: 'প্রাইভেসি পলিসি',
  claim: 'নিন',
  claimed: 'নেওয়া হয়েছে',
  buy: 'কিনুন',
  notEnoughCoins: 'আরও কয়েন দরকার',
  tutorialHint: 'হাইলাইট করা ব্লকটি টেনে বা ট্যাপ করে লাইন পূরণ করুন!',
  bombPrompt: 'বোর্ডের যেকোনো ঘরে ট্যাপ করুন — ৫টি ঘর ভাঙবে!',
  cancel: 'বাতিল',
  streak: 'স্ট্রিক',
  offlineTitle: 'ইন্টারনেট নেই',
  offlineMsg: 'চিন্তা নেই! আপনার খেলার অগ্রগতি ডিভাইসে সংরক্ষিত থাকে এবং অফলাইনেও খেলা যায়।',
  ok: 'ঠিক আছে',
  exitTitle: 'খেলা ছেড়ে যাবেন?',
  exitMsg: 'এই রাউন্ডের বর্তমান বোর্ডের অগ্রগতি রিসেট হয়ে যাবে।',
  stay: 'খেলতে থাকুন',
  leave: 'হোমে যান',
  adBannerPlaceholder: 'ব্যানার অ্যাড নিরাপদ জায়গা',
  spinNow: 'পুরস্কারের জন্য ঘোরান',
  spinning: 'ঘুরছে...',
  searchGames: 'গেম খুঁজুন...',
  journeyMap: 'অ্যাডভেঞ্চার ম্যাপ',
  iceLeft: 'বরফ',
  reliefTag: 'সহজ লেভেল',
  loading: 'ক্রিস্টাল লোড হচ্ছে...',
  back: 'পেছনে',
  downloadZip: 'Android ZIP ডাউনলোড (v1.0.8)',
  downloadingZip: 'ZIP তৈরি হচ্ছে...',
  zipReady: 'ZIP ডাউনলোড শুরু হয়েছে!',
  zipError: 'ডাউনলোড হয়নি, আবার চেষ্টা করুন।',
};

export function getCopy(lang: Language): Copy {
  return lang === 'bn' ? BN : EN;
}
