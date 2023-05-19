# S3 Performance Testing Script

This Bash script performs performance testing on Amazon S3 object operations such as uploads, downloads, deletes, and listing. It utilizes the `warp` tool for executing concurrent operations. The script reads a configuration file (`config.json`) to specify the S3 bucket, object, and other parameters for testing.

## Prerequisites

- Linux environment (tested on RHEL 7)
- Bash shell
- `jq` command-line JSON processor
- `warp` tool for concurrent operations on S3 objects

## Usage

1. Place the script (`s3_performance_test.sh`) and the configuration file (`config.json`) in the same directory.
2. Modify the `config.json` file to specify the S3 bucket, object, and other test parameters.
3. Run the script using the following command:

   ```bash
   ./s3_performance_test.sh
   ```

## Output

The script will generate the following output files:

- `s3_performance_test_YYYYMMDD_HHMMSS.log`: This file contains the log output of the script, including information, warnings, and errors.
- `s3_performance_test_YYYYMMDD_HHMMSS.json`: This file contains the summarized results of the S3 performance tests in JSON format.

Make sure to review the log file for any warnings or errors encountered during the script execution. The JSON results file provides a summary of the performance tests, including metrics such as upload/download/delete times and success/failure counts.

It is recommended to analyze the results file to gain insights into the S3 object performance under the specified test conditions.

## Cleanup

The script automatically cleans up the local files created during the testing process.

## License

This project is licensed under the MIT License.

## Contributing

Contributions are welcome!

## Issues

If you encounter any issues or have suggestions, please open an issue on GitHub.

## to-do
...
