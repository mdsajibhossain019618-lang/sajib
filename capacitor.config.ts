import type { CapacitorConfig } from '@capacitor/cli';

const config: CapacitorConfig = {
  appId: 'com.sajib.prism_pop',
  appName: 'Prism Pop',
  webDir: 'dist',
  backgroundColor: '#19123B',
  android: {
    allowMixedContent: false,
    backgroundColor: '#19123B',
  },
};

export default config;
