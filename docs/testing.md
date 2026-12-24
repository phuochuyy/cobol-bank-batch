# Testing

| Level | What it shows |
|-------|---------------|
| Unit ([`tests/unit/`](../tests/unit/)) | Single paragraphs with [COBOL Check](https://github.com/openmainframeproject/cobol-check): rounding, overflow, who earns interest, and every reject rule. The tests also have to fail on deliberately broken copies of the programs. |
| Program ([`tests/job/`](../tests/job/)) | Each step with real files: return codes, FILE STATUS errors, and results compared with independent Python models |
| Job ([`tests/job/test-job.sh`](../tests/job/test-job.sh)) | Empty input, too many rejects, a disk that fills up while transactions are being posted, and three days in a row. After a restart, all files must equal those of a run without the failure. |
| Regression ([`tests/expected/`](../tests/expected/)) | The report and the reject file of the sample day, compared byte for byte |
| z/OS ([`tests/zos/test-zos.sh`](../tests/zos/test-zos.sh)) | The z/OS copies of the programs are up to date and valid IBM COBOL, give the same results as the normal job when they run under GnuCOBOL on fixed-length files, and match their JCL (DD names, record lengths) |

The full-disk test found a real bug: interest records could be missing from the journal while the job ended normally.
GnuCOBOL returns FILE STATUS 00 from CLOSE even when the last buffer could not be written. RECON now detects the loss,
and a second full-disk test shows that it also finds a report that lost its last page.
