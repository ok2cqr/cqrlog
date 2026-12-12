# legacy/

The two units the DXCC parser replaced, kept as the reference the tests
compare the new engine against:

- `odbec.pas` — the custom collation of the table index
- `znacmech.pas` — the old prefix engine

CQRLOG itself no longer uses them. The test runner compiles them with
`-dnuse_ddata`, so `znacmech` does not pull in `dData` and the LCL.
