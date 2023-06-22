#iterative bucket creation

bucket_counter = itertools.count(1)
name = '{prefix}{num}'.format(
    prefix=PREFIX,
    num=next(bucket_counter),
    )
s3.create_bucket(Bucket=name)
