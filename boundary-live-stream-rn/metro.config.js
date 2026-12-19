// Measure's Metro wrapper gives every production bundle a patch ID. The app
// reports it with every event, and upload_patch.sh uses it to symbolicate
// crashes from an over-the-air update with that update's source map.
const { getDefaultConfig } = require('expo/metro-config');
const { withMeasureConfig } = require('@measuresh/react-native/metro');

module.exports = withMeasureConfig(getDefaultConfig(__dirname));
