export class AppError extends Error {
  constructor(status,code,message,details) { super(message);this.status=status;this.code=code;this.details=details; }
}
export function assert(condition,status,code,message) { if(!condition) throw new AppError(status,code,message); }
export function errorMiddleware(error,req,res,next) {
  if(res.headersSent) return next(error);
  if(error.name==='ZodError') return res.status(400).json({error:{code:'validation',message:'Check the submitted fields.',details:error.issues.map(i=>({path:i.path.join('.'),message:i.message}))}});
  if(error.code===11000) return res.status(409).json({error:{code:'duplicate',message:'A record with this identifier already exists.'}});
  if(error.type==='entity.too.large') return res.status(413).json({error:{code:'too_large',message:'Request is too large.'}});
  if(error instanceof SyntaxError && error.status===400) return res.status(400).json({error:{code:'invalid_json',message:'Request contains invalid JSON.'}});
  if(error.status) return res.status(error.status).json({error:{code:error.code||'request_failed',message:error.message,...(error.details?{details:error.details}:{})}});
  console.error('Request failed:',error.name,error.code||'internal_error');
  return res.status(500).json({error:{code:'internal_error',message:'The request could not be completed. Please try again.'}});
}


