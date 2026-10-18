# Export response metadata

QA-112 gives sales-ledger exports a server-authored Korean filename containing the selected representative and normalized period. API Gateway owns public CORS responses, so the backend's exposed-header setting alone cannot make `Content-Disposition` readable by the browser. The main gateway now exposes that response header alongside `X-Correlation-Id`.

This preserves the existing allowed origins, methods, request headers and authorization. No credential or role grant is added. Purchase workbook contents and retired UAT resources remain independent. Rebuilding filenames from stale client-side directory data was rejected because the export snapshot owns the selected name and default dates.

Validate with Terraform format, bootstrap/prototype initialization, validation and mock tests, the existing script/lint/security gates, then inspect the trusted-main remote-state plan. Apply through the protected typed-confirmation workflow only after reviewing that plan. Reject replacements or unrelated mutations. Verify the live main API CORS exposed-header list and an authorized shipping-browser download separately from CI/apply success.
