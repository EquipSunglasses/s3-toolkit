# Vault to Vault Migration

This script facilitates the migration of objects from a source S3 bucket to a target S3 bucket. It supports various features such as chain of custody logging, migration speed measurement, object metadata export, retention copy logging, and dry run mode.

## Prerequisites

- AWS CLI: The AWS Command Line Interface must be installed and configured with appropriate credentials.
- `jq` and `awscli` packages: These packages are required and can be installed using the package manager specific to your operating system.

## Getting Started

1. Clone the repository:
   ```
   git clone https://github.com/equipsunglasses/v2v.git
   ```

2. Configure the migration parameters:

Modify the `config.json` file to provide the necessary configuration details for your migration. The following fields need to be updated:

- `SOURCE_BUCKET`: The name of the source S3 bucket.
- `TARGET_BUCKET`: The name of the target S3 bucket.
- `SOURCE_S3_ENDPOINT`: The endpoint URL of the source S3 bucket.
- `TARGET_S3_ENDPOINT`: The endpoint URL of the target S3 bucket.
- `TIMESTAMP`: The timestamp format to be used in log file names.
- `CHAIN_OF_CUSTODY_LOG`: The path to the chain of custody log file.
- `MIGRATION_SPEED_LOG`: The path to the migration speed log file.
- `OBJECT_METADATA_EXPORT_LOG`: The path to the object metadata export log file.
- `RETENTION_COPY_LOG`: The path to the retention copy log file.
- `DRY_RUN`: Set to `true` for dry run mode or `false` for actual migration.

3. Execute the migration script:

   ```
   bash migration_script.sh
   ```

The script will read the configuration from the `config.json` file and perform the necessary actions based on the provided parameters.

## Functionality

- Chain of Custody Logging: The script logs migration actions in a chain of custody log file.
- Migration Speed Measurement: The script measures the migration speed and logs the results in a migration speed log file.
- Object Metadata Export: The script exports object metadata, including name, creation date, and retention expiration time, to an object metadata export log file.
- Retention Copy Logging: The script logs retention copy actions in a retention copy log file.
- Dry Run Mode: The script supports a dry run mode to simulate the migration without performing the actual copy.

## License

This project is licensed under the MIT License.

## Contributing

Contributions are welcome!

## Issues

If you encounter any issues or have suggestions, please open an issue on GitHub.

## to-do
1) RPM Packaging
 JQ and AWS CLI deps
2) Validate Process
3) Diagram
4) Patent
