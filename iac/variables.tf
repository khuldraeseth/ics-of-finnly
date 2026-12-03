variable "deployment_name" {
  type = string
}

variable "aws_region" {
  type = string
}

variable "object_name" {
  type    = string
  default = "cal.ics"
}

variable "calendar_url" {
  type = string
}

variable "time_zone" {
  type = string
}
