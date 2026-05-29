# Dependencies - Offline Bundle

This folder contains the top 7 most common UI dependencies bundled locally for offline use.

## Offline-Capable (No Internet Required)

✅ **React** - `react.production.min.js`  
✅ **ReactDOM** - `react-dom.production.min.js`  
✅ **Babel** - `babel.min.js` (for JSX transpilation)  
✅ **Axios** - `axios.min.js` (HTTP client)  
✅ **Tailwind CSS** - `tailwindcss.js` (styling)  
✅ **React Router** - `react-router-dom.min.js` (routing)  
✅ **Prettier** - `prettier-standalone.js` + parsers (code formatting)  

## Requires Internet (ESM-Only Libraries)

⚠️ These libraries are ESM-only and currently require internet connection:
- **lucide-react** (icons)
- **framer-motion** (animations)
- **react-hook-form** (forms)
- **date-fns** (date utilities)

These will automatically fall back to CDN if used in your code.

## To Update Dependencies

Run the download script:
```bash
./download-dependencies.sh
```

## Adding to Xcode Project

1. In Xcode, right-click on the `HTMLViewer` folder
2. Select "Add Files to PrivateViewer..."
3. Select the `Dependencies` folder
4. Make sure "Create folder references" is selected (blue folder icon)
5. Ensure all .js files are included in the target

