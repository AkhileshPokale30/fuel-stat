import { readFileSync } from 'node:fs';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { doc, serverTimestamp, setDoc } from 'firebase/firestore';

// Optional development fixture, deliberately restricted to the local emulator.
// Cannot write to a real Firebase project; not invoked by the Flutter app.
if (!process.env.FIRESTORE_EMULATOR_HOST ||
    !/^(127\.0\.0\.1|localhost):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST)) {
  throw new Error('Set FIRESTORE_EMULATOR_HOST=127.0.0.1:8080; seed is emulator-only');
}
const environment = await initializeTestEnvironment({
  projectId: 'demo-fuel-rewards',
  firestore: { rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8') },
});
try {
  await environment.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const stations = [
      ['dev-indianoil','IndianOil Indiranagar','IndianOil','Indiranagar, Bengaluru',12.9784,77.6408,true,10480,9250],
      ['dev-hp','HP Fuel Station Koramangala','HP','Koramangala, Bengaluru',12.9352,77.6245,true,10500,9270],
      ['dev-bpcl','BPCL HSR Layout','BPCL','HSR Layout, Bengaluru',12.9116,77.6473,false,10500,9260],
      ['dev-shell','Shell Bellandur','Shell','Bellandur, Bengaluru',12.9252,77.6767,false,10500,9350],
    ];
    for (const [id,name,brand,address,latitude,longitude,isPartner,petrolPricePaise,dieselPricePaise] of stations) {
      await setDoc(doc(db, 'stations', id), {
        id, name: '[DEVELOPMENT DEMO] ' + name, brand, address,
        latitude, longitude, isPartner, petrolPricePaise, dieselPricePaise,
        active: true, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
        developmentSeed: true,
      });
    }
  });
  console.log('Seeded four LOCAL EMULATOR demo stations. No real partner integrations.');
} finally {
  await environment.cleanup();
}
