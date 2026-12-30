import { Controller, Get, NotFoundException, Param, Res } from "@nestjs/common";
import { ApiTags } from "@nestjs/swagger";
import type { Response } from "express";
import { Public } from "../../auth/public.decorator";
import { RecipeContentService } from "./recipe-content.service";

/**
 * M-28 App 读取端：**公开**（食谱内容不含用户数据，且 App 可能在登录前展示）。
 *
 * 关键：`files/:name` **原样返回存库的字符串**，绝不重新序列化——
 * 否则字节变化会让 App 端算出的 SHA-256 与 manifest.checksum 对不上。
 */
@ApiTags("recipe-content-pack")
@Public()
@Controller("recipe-content/pack")
export class RecipeContentPackController {
  constructor(private readonly content: RecipeContentService) {}

  /** 当前发布版本的 manifest；从未发布过返回 404（App 端据此回退内置种子）。 */
  @Get("manifest")
  async manifest() {
    const manifest = await this.content.getManifest();
    if (!manifest) throw new NotFoundException("no_release");
    return manifest;
  }

  @Get("files/:name")
  async file(@Param("name") name: string, @Res() res: Response) {
    const body = await this.content.getPackFile(name);
    if (body === null) throw new NotFoundException("no_release");
    // 用 send(string) 而不是 json(object)：前者原样发送，后者会重新序列化。
    res.type("application/json; charset=utf-8").send(body);
  }
}