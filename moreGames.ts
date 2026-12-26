/**
 * All 51 bundled games preserved faithfully from lib/more_games.dart.
 */
export interface MoreGame {
  name: string;
  packageId: string;
  kind: string;
  c1: string;
  c2: string;
  emoji: string;
  order: number;
}

export const MORE_GAMES: MoreGame[] = [
  { name: 'Snake Escape', packageId: 'com.sajib.snake_escape', kind: 'snake', c1: '#7DE85C', c2: '#1FA84F', emoji: '🐍', order: 0 },
  { name: 'Mahjong Bloom', packageId: 'com.sajib.mahjong_bloom', kind: 'mahjong', c1: '#FFB3D9', c2: '#E7549B', emoji: '🌸', order: 1 },
  { name: 'Pixel Reef', packageId: 'com.sajib.pixel_reef', kind: 'reef', c1: '#38C8FF', c2: '#1466D6', emoji: '🐠', order: 2 },
  { name: 'Bubble Bakery', packageId: 'com.sajib.bubble_bakery', kind: 'bakery', c1: '#FFC94D', c2: '#FF7A59', emoji: '🧁', order: 3 },
  { name: 'Neon Traffic Sort', packageId: 'com.sajib.neon_traffic_sort', kind: 'emoji', c1: '#7A5CFF', c2: '#241B57', emoji: '🚗', order: 4 },
  { name: 'Gem Garden Merge', packageId: 'com.sajib.gem_garden_merge', kind: 'emoji', c1: '#5CE88A', c2: '#0E8C5F', emoji: '💎', order: 5 },
  { name: 'Lantern River', packageId: 'com.sajib.lantern_river', kind: 'emoji', c1: '#FFAA28', c2: '#D64550', emoji: '🏮', order: 6 },
  { name: 'Candy Conveyor', packageId: 'com.sajib.candy_conveyor', kind: 'emoji', c1: '#FF5CA8', c2: '#C2185B', emoji: '🍬', order: 7 },
  { name: 'Pyramid Pairs', packageId: 'com.sajib.pyramid_pairs', kind: 'emoji', c1: '#FFDC3C', c2: '#B5651D', emoji: '🔺', order: 8 },
  { name: 'Bubble Reef Rescue', packageId: 'com.sajib.bubble_reef_rescue', kind: 'emoji', c1: '#3ED6C5', c2: '#1466D6', emoji: '🫧', order: 9 },
  { name: 'Clockwork Keys', packageId: 'com.sajib.clockwork_keys', kind: 'emoji', c1: '#FFC94D', c2: '#8A4FFF', emoji: '🗝️', order: 10 },
  { name: 'Fruit Slice Stand', packageId: 'com.sajib.fruit_slice_stand', kind: 'emoji', c1: '#7DE85C', c2: '#E7549B', emoji: '🍉', order: 11 },
  { name: 'Ice Cream Stack', packageId: 'com.sajib.ice_cream_stack', kind: 'emoji', c1: '#FFB3D9', c2: '#8A4FFF', emoji: '🍦', order: 12 },
  { name: 'Starlight Sudoku', packageId: 'com.sajib.starlight_sudoku', kind: 'sudoku', c1: '#4A5FD9', c2: '#1B2566', emoji: '⭐', order: 13 },
  { name: 'Garden Hose Puzzle', packageId: 'com.sajib.garden_hose_puzzle', kind: 'emoji', c1: '#46D26E', c2: '#0E8C7F', emoji: '🌻', order: 14 },
  { name: 'Robot Repair Sort', packageId: 'com.sajib.robot_repair_sort', kind: 'emoji', c1: '#3ED6C5', c2: '#334155', emoji: '🤖', order: 15 },
  { name: 'Pearl Dive', packageId: 'com.sajib.pearl_dive', kind: 'emoji', c1: '#BFE9FF', c2: '#5B7CFF', emoji: '🦪', order: 16 },
  { name: 'Pizza Topping Rush', packageId: 'com.sajib.pizza_topping_rush', kind: 'emoji', c1: '#FFAA28', c2: '#D64550', emoji: '🍕', order: 17 },
  { name: 'Crystal Cave Match', packageId: 'com.sajib.crystal_cave_match', kind: 'emoji', c1: '#AA64FF', c2: '#241B57', emoji: '🔮', order: 18 },
  { name: 'Paper Plane Post', packageId: 'com.sajib.paper_plane_post', kind: 'emoji', c1: '#38C8FF', c2: '#5B7CFF', emoji: '✈️', order: 19 },
  { name: 'Bamboo Panda Merge', packageId: 'com.sajib.bamboo_panda_merge', kind: 'emoji', c1: '#7DE85C', c2: '#14532D', emoji: '🐼', order: 20 },
  { name: 'Treasure Map Tiles', packageId: 'com.sajib.treasure_map_tiles', kind: 'emoji', c1: '#FFDC3C', c2: '#B5651D', emoji: '🗺️', order: 21 },
  { name: 'Neon Brick Breaker', packageId: 'com.sajib.neon_brick_breaker', kind: 'emoji', c1: '#FF5CA8', c2: '#120B33', emoji: '🧱', order: 22 },
  { name: 'Tea House Sort', packageId: 'com.sajib.tea_house_sort', kind: 'tea', c1: '#3ED6C5', c2: '#0E8C7F', emoji: '🍵', order: 23 },
  { name: 'Firefly Forest', packageId: 'com.sajib.firefly_forest', kind: 'emoji', c1: '#FFDC3C', c2: '#14532D', emoji: '✨', order: 24 },
  { name: 'Burger Tower', packageId: 'com.sajib.burger_tower', kind: 'emoji', c1: '#FFAA28', c2: '#D64550', emoji: '🍔', order: 25 },
  { name: 'Snow Globe Shake', packageId: 'com.sajib.snow_globe_shake', kind: 'emoji', c1: '#BFE9FF', c2: '#5B7CFF', emoji: '❄️', order: 26 },
  { name: 'Kite Festival', packageId: 'com.sajib.kite_festival', kind: 'emoji', c1: '#FFAA28', c2: '#E7549B', emoji: '🪁', order: 27 },
  { name: 'Aquarium Builder', packageId: 'com.sajib.aquarium_builder', kind: 'emoji', c1: '#38C8FF', c2: '#0B3D91', emoji: '🐟', order: 28 },
  { name: 'Honeycomb Harvest', packageId: 'com.sajib.honeycomb_harvest', kind: 'emoji', c1: '#FFDC3C', c2: '#F59A00', emoji: '🍯', order: 29 },
  { name: 'Metro Line Puzzle', packageId: 'com.sajib.metro_line_puzzle', kind: 'emoji', c1: '#FF5C5C', c2: '#1466D6', emoji: '🚇', order: 30 },
  { name: 'Cupcake Match', packageId: 'com.sajib.cupcake_match', kind: 'emoji', c1: '#FFB3D9', c2: '#AA64FF', emoji: '🧁', order: 31 },
  { name: 'Volcano Gem Drop', packageId: 'com.sajib.volcano_gem_drop', kind: 'emoji', c1: '#FF7A59', c2: '#334155', emoji: '🌋', order: 32 },
  { name: 'Origami Birds', packageId: 'com.sajib.origami_birds', kind: 'emoji', c1: '#FFFFFF', c2: '#5B7CFF', emoji: '🦢', order: 33 },
  { name: 'Farm Harvest Sort', packageId: 'com.sajib.farm_harvest_sort', kind: 'emoji', c1: '#FFDC3C', c2: '#46D26E', emoji: '🌾', order: 34 },
  { name: 'Moon Bakery Merge', packageId: 'com.sajib.moon_bakery_merge', kind: 'emoji', c1: '#FFDC3C', c2: '#241B57', emoji: '🌙', order: 35 },
  { name: 'Bubble Tea Sort', packageId: 'com.sajib.bubble_tea_sort', kind: 'emoji', c1: '#C4A6FF', c2: '#0E8C7F', emoji: '🧋', order: 36 },
  { name: 'Castle Brick Sort', packageId: 'com.sajib.castle_brick_sort', kind: 'emoji', c1: '#AA64FF', c2: '#F59A00', emoji: '🏰', order: 37 },
  { name: 'Rainy Day Puddles', packageId: 'com.sajib.rainy_day_puddles', kind: 'emoji', c1: '#5B7CFF', c2: '#FF5C5C', emoji: '☔', order: 38 },
  { name: 'Safari Photo Snap', packageId: 'com.sajib.safari_photo_snap', kind: 'emoji', c1: '#FFAA28', c2: '#8A6D3B', emoji: '🦁', order: 39 },
  { name: 'Sushi Train', packageId: 'com.sajib.sushi_train', kind: 'emoji', c1: '#FF8FA3', c2: '#14532D', emoji: '🍣', order: 40 },
  { name: 'Aurora Tiles', packageId: 'com.sajib.aurora_tiles', kind: 'emoji', c1: '#46D26E', c2: '#241B57', emoji: '🌌', order: 41 },
  { name: 'Toy Train Sort', packageId: 'com.sajib.toy_train_sort', kind: 'emoji', c1: '#FF5C5C', c2: '#1466D6', emoji: '🚂', order: 42 },
  { name: 'Rose Garden Pairs', packageId: 'com.sajib.rose_garden_pairs', kind: 'emoji', c1: '#FF8FC2', c2: '#C2185B', emoji: '🌹', order: 43 },
  { name: 'Space Cargo Sort', packageId: 'com.sajib.space_cargo_sort', kind: 'emoji', c1: '#38C8FF', c2: '#241B57', emoji: '🚀', order: 44 },
  { name: 'Lemonade Stand Merge', packageId: 'com.sajib.lemonade_stand_merge', kind: 'emoji', c1: '#FFDC3C', c2: '#46D26E', emoji: '🍋', order: 45 },
  { name: 'Ink Brush Stroke', packageId: 'com.sajib.ink_brush_stroke', kind: 'emoji', c1: '#F5F0E6', c2: '#334155', emoji: '🖌️', order: 46 },
  { name: 'Coral Castle Match', packageId: 'com.sajib.coral_castle_match', kind: 'emoji', c1: '#FF8FA3', c2: '#0E8C7F', emoji: '🐚', order: 47 },
  { name: 'Hot Air Balloon Pop', packageId: 'com.sajib.hot_air_balloon_pop', kind: 'emoji', c1: '#FF5CA8', c2: '#38C8FF', emoji: '🎈', order: 48 },
  { name: 'Chocolate Factory Sort', packageId: 'com.sajib.chocolate_factory_sort', kind: 'emoji', c1: '#B5651D', c2: '#E7549B', emoji: '🍫', order: 49 },
  { name: 'Firework Finale', packageId: 'com.sajib.firework_finale', kind: 'emoji', c1: '#FFDC3C', c2: '#AA64FF', emoji: '🎆', order: 50 },
];
