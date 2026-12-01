/** @type {import('tailwindcss').Config} */
module.exports = {
  content: [
    './app/**/*.{js,ts,jsx,tsx,mdx}',
    './components/**/*.{js,ts,jsx,tsx,mdx}',
  ],
  theme: {
    extend: {
      // Sizes the components use that aren't in Tailwind's defaults. Without them, those classes do nothing.
      spacing: { 4.5: '1.125rem' },
      opacity: { 12: '0.12' },
      colors: {
        void: '#07080D',
        panel: 'rgba(255,255,255,0.045)',
        'panel-2': 'rgba(255,255,255,0.08)',
        border: 'rgba(255,255,255,0.10)',
        'border-strong': 'rgba(255,255,255,0.18)',
        brand: { blue: '#5E8FFF', purple: '#9B6DFF' },
        text: { 1: '#F5F6FA', 2: '#9399AC', 3: '#5A6072' },
        success: '#3DD68C',
        warning: '#F5B942',
        danger: '#F26D6D',
      },
      fontFamily: {
        sans: ['Inter', 'sans-serif'],
        mono: ['JetBrains Mono', 'monospace'],
      },
      backgroundImage: {
        'brand-gradient': 'linear-gradient(135deg, #5E8FFF, #9B6DFF)',
      },
    },
  },
  plugins: [],
}
