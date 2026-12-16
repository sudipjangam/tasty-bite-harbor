import fs from 'fs';
import path from 'path';

// Read package.json
const packagePath = path.join(process.cwd(), 'package.json');
const pkg = JSON.parse(fs.readFileSync(packagePath, 'utf8'));
const version = pkg.version;

// Parse version (e.g., 1.0.1)
const [major, minor, patch] = version.split('.').map(Number);

// Calculate versionCode (e.g., 10001)
const versionCode = (major * 10000) + (minor * 100) + patch;
const versionName = version;

// Update android/app/build.gradle
const gradlePath = path.join(process.cwd(), 'android', 'app', 'build.gradle');
let gradleContent = fs.readFileSync(gradlePath, 'utf8');

gradleContent = gradleContent.replace(/versionCode \d+/, `versionCode ${versionCode}`);
gradleContent = gradleContent.replace(/versionName "[^"]+"/, `versionName "${versionName}"`);

fs.writeFileSync(gradlePath, gradleContent);

// Update public/version.json and dist/version.json if it exists
const buildDate = new Date();
const versionInfo = {
  version: versionName,
  buildTimestamp: buildDate.getTime().toString(),
  buildDate: buildDate.toISOString()
};
const publicVersionPath = path.join(process.cwd(), 'public', 'version.json');
fs.writeFileSync(publicVersionPath, JSON.stringify(versionInfo, null, 2));

const distVersionPath = path.join(process.cwd(), 'dist', 'version.json');
if (fs.existsSync(path.dirname(distVersionPath))) {
  fs.writeFileSync(distVersionPath, JSON.stringify(versionInfo, null, 2));
}

console.log(`Synced Android version to ${versionName} (${versionCode}) and updated version.json`);
