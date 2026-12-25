# መጋዘን፣ ገበያ እና የቆጠራ ሲስተም

`ቆጠራ`ን ወደ `መጋዘን` ውስጥ በFocus Mode በማካተት እና `ገበያ`ን በታችኛው የዳሰሳ ባር (Bottom Navigation Bar) ውስጥ በማስገባት የተገነባ GitHub-ready ፕሮጀክት።

## GitHub Pages ላይ ወዲያውኑ መሞከር
1. Repository **Settings -> Pages** ውስጥ `main` branch እና `/ (root)` ይምረጡ።
2. ዳታቤዝ ሳይገናኝ እንኳን በDemo Mode ወዲያውኑ ይሠራል።

## ከLive Supabase ጋር ማገናኘት
1. `supabase/migrations/20261225_01_market_and_tally.sql`ን በSupabase SQL Editor ውስጥ ያሂዱ።
2. `src/config/tabs.config.js` ውስጥ `SUPABASE_URL` እና `SUPABASE_ANON_KEY` ይሙሉ።
