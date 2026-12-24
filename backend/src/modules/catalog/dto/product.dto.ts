import { Transform } from 'class-transformer';

import {
  IsString,
  IsNotEmpty,
  MaxLength,
  IsInt,
  Min,
  Max,
  IsEnum,
  IsBoolean,
  ValidateIf,
} from 'class-validator';

export enum ProductSectorCode {
  GOODS_DISTRIBUTION = 'GOODS_DISTRIBUTION',
  SERVICE = 'SERVICE',
  PRODUCTION_TRANSPORT = 'PRODUCTION_TRANSPORT',
  RENTAL_AGENT = 'RENTAL_AGENT',
  DIGITAL_CONTENT = 'DIGITAL_CONTENT',
  OTHER = 'OTHER',
}

export class CreateProductDto {
  @ValidateIf((_, value) => value !== undefined)
  @Transform(({ value }) =>
    typeof value === 'string' ? value.trim() : value,
  )
  @IsString()
  @IsNotEmpty()
  @MaxLength(200)
  sku?: string;

  @ValidateIf((_, value) => value !== undefined)
  @Transform(({ value }) =>
    typeof value === 'string' ? value.trim() : value,
  )
  @IsString()
  @IsNotEmpty()
  @MaxLength(200)
  barcode?: string;

  @Transform(({ value }) =>
    typeof value === 'string' ? value.trim() : value,
  )
  @IsString()
  @IsNotEmpty()
  @MaxLength(200)
  name!: string;

  @Transform(({ value }) =>
    typeof value === 'string' ? value.trim() : value,
  )
  @IsString()
  @IsNotEmpty()
  @MaxLength(200)
  unit!: string;

  @IsInt()
  @Min(0)
  @Max(Number.MAX_SAFE_INTEGER)
  price_vnd!: number;

  @IsEnum(ProductSectorCode)
  sector_code!: ProductSectorCode;
}

export class UpdateProductDto extends CreateProductDto {
  @IsInt()
  @Min(1)
  @Max(2147483647)
  version!: number;

  @ValidateIf((_, value) => value !== undefined)
  @IsBoolean()
  is_active?: boolean;
}
