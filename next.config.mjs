export default {
  devIndicators: false,
  poweredByHeader: false,
  serverExternalPackages: ['fflate'],
  turbopack: { root: process.cwd() },
  outputFileTracingRoot: process.cwd(),
  outputFileTracingExcludes: { '/*': ['./data/**/*', './ios/**/*', './test-results/**/*'] },
};
