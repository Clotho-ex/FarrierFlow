# Release deletion and disclosure fixes

User-authorized implementation following the November 27 read-only review.
Work sequentially. Do not commit, upload, deploy, publish metadata, or delete
the owner's cloud account.

1. Add explicit authenticated deletion with manual Apple revocation when fresh
   Apple credentials are unavailable. Preserve owner/session checks, durable
   receipts, leases and cloud cleanup checks. Test authorization, retries and
   worker completion without claiming that Apple tokens were revoked.
2. Remove the local-journal prerequisite. Resolve the account's workspace on
   the server, including accounts whose first bootstrap never completed.
   Preserve account mismatch guards and fence the initiating local business.
   Test empty-store deletion and ambiguous receipts across relaunch.
3. Add subscription management, manual Apple revocation help and truthful
   processing guidance to the existing native deletion interface. Validate
   runtime behavior and accessibility on supported simulators.
4. Correct app privacy declarations and prepare policy, support, release notes
   and App Review copy for optional cloud backup. Do not publish them.

Validation: failing regressions first, Node deletion suite, rollback-only SQL
contracts, focused Swift deletion/transport/configuration tests, related sync
and photo regressions, simulator UI checks, build, and final diff review.
Keep Production unchanged. Deployment and disposable-account live acceptance
remain separate release gates.

Final evidence and deployment prerequisites are recorded in
`docs/handoffs/release-sync-1.2.0-fixes.md`. All four local implementation steps
and validation are complete. Independent code and simulator screenshot reviews
have no remaining findings. Production deployment, public policy/metadata
publication and disposable-account real-service acceptance remain unperformed.
