"""Lists stopped servers. Their disks still cost money."""
import boto3


def stopped(ec2):
    names = []
    pages = ec2.get_paginator("describe_instances").paginate(
        Filters=[{"Name": "instance-state-name", "Values": ["stopped"]}])
    for page in pages:                      # AWS answers in pages
        for group in page["Reservations"]:
            for server in group["Instances"]:
                tags = {t["Key"]: t["Value"] for t in server.get("Tags", [])}
                names.append((server["InstanceId"], tags.get("Name", "no name")))
    return names


if __name__ == "__main__":
    for server_id, name in stopped(boto3.client("ec2", region_name="ap-south-1")):
        print(server_id, name)
