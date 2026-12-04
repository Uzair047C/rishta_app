import { createParamDecorator, ExecutionContext } from '@nestjs/common';
import { UserRow } from '../db/types';

export const CurrentUser = createParamDecorator(
  (data: keyof UserRow | undefined, context: ExecutionContext) => {
    const request = context.switchToHttp().getRequest();
    const user = request.user as UserRow | undefined;
    if (!user) return undefined;
    // No field requested: every call site declares `@CurrentUser() userId: string`,
    // so hand back the id — returning the whole row object put JSON into uuid
    // params ("invalid input syntax for type uuid", proven on live Postgres).
    if (!data) return user.id;
    return user[data];
  },
);