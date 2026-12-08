const { env, assertEnv } = require('./config/env');

assertEnv();
const { createApp } = require('./app');

createApp().listen(env.port, () => console.log(`DMMS API listening on :${env.port}`));
