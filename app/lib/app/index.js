"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
const tslib_1 = require("tslib");
const load_1 = tslib_1.__importDefault(require("./load"));
const PATH = '--path';
const VERSION = '--version';
const { argv = [] } = process;
const param = argv[2];
const usage = `Usage:
  node app/index.js ${PATH} /absolute/path/to/app/server.js
  node app/index.js ${VERSION}`;
const isInteractiveTTY = Boolean(process.stdin.isTTY && process.stdout.isTTY);
if (param === PATH) {
    if (!argv[3]) {
        console.error('[markdown-preview.nvim] Missing script path.\n' + usage);
        process.exit(1);
    }
    if (isInteractiveTTY) {
        console.error('[markdown-preview.nvim] This command is launched by (neo)vim via RPC and is not meant to run directly in a terminal.\nUse :MarkdownPreview inside (neo)vim.\n' + usage);
        process.exit(1);
    }
    (0, load_1.default)(argv[3]).run();
}
else if (param === VERSION) {
    // tslint:disable-next-line
    console.log('0.0.10');
}
else {
    console.error('[markdown-preview.nvim] Invalid arguments.\n' + usage);
    process.exit(1);
}
