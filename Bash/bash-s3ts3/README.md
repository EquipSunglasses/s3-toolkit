# Vault to Vault Migration

This script facilitates the migration of objects from a source S3 bucket to a target S3 bucket. It supports various features such as chain of custody logging, migration speed measurement, object metadata export, retention copy logging, and dry run mode.

## Prerequisites

- `jq`, `s5cmd`, and `awscli` packages: These packages are required and can be installed using the package manager specific to your operating system.

## Getting Started

1. Clone the repository:
   ```
   git clone https://github.com/equipsunglasses/v2v.git
   ```

2. Configure the migration parameters:

Modify the `config.json` file to provide the necessary configuration details for your migration.


3. Execute the migration script:

   ```
   chmod +x s3ts3.sh
   bash s3ts3.sh
   ```

The script will read the configuration from the `config.json` file and perform the migration based on the provided parameters.

## Functionality

- Chain of Custody Logging: The script logs migration actions in a chain of custody log file.
- Migration Speed Measurement: The script measures the migration speed and logs the results in a migration speed log file.
- Object Metadata Export: The script exports object metadata, including name, creation date, and retention expiration time, to an object metadata export log file.
- Dry Run Mode: The script supports a dry run mode to simulate the migration without performing the actual copy.

## License

This project is licensed under the MIT License.

## Contributing

Contributions are welcome!

## Issues

If you encounter any issues or have suggestions, please open an issue on GitHub.

## to-do
2) RPM Packaging
3) Diagram
