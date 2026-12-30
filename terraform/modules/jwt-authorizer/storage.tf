resource "aws_s3_bucket" "jwks" {
  count         = local.create_bucket ? 1 : 0
  region        = local.region
  bucket        = var.jwks_bucket_name
  force_destroy = false
}

resource "aws_s3_bucket_public_access_block" "jwks" {
  count                   = local.create_bucket ? 1 : 0
  region                  = local.region
  bucket                  = aws_s3_bucket.jwks[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "jwks" {
  count  = local.create_bucket ? 1 : 0
  region = local.region
  bucket = aws_s3_bucket.jwks[0].id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "jwks" {
  count  = local.create_bucket ? 1 : 0
  region = local.region
  bucket = aws_s3_bucket.jwks[0].id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_policy" "tls" {
  count      = local.create_bucket ? 1 : 0
  region     = local.region
  bucket     = aws_s3_bucket.jwks[0].id
  depends_on = [aws_s3_bucket_public_access_block.jwks]
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [local.bucket_arn, "${local.bucket_arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}
